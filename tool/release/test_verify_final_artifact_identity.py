import hashlib
import pathlib
import plistlib
import tempfile
import unittest
import zipfile

from verify_final_artifact_identity import android_identity, ios_archive, ios_info_identity


class FinalArtifactIdentityTest(unittest.TestCase):
    expected = {"package": "com.bilhealth.bodyintelligencelog", "version": "1.0.0", "build": "37"}

    def info(self, **changes):
        return plistlib.dumps({"CFBundleIdentifier": self.expected["package"],
                              "CFBundleShortVersionString": "1.0.0",
                              "CFBundleVersion": "37", **changes})

    def test_ios_binary_plist_identity(self):
        raw = plistlib.dumps(plistlib.loads(self.info()), fmt=plistlib.FMT_BINARY)
        result = ios_info_identity(raw, **self.expected)
        self.assertEqual(result["build"], "37")
        self.assertFalse(result["signing_verified_by_this_check"])

    def test_ios_each_identity_field_must_match(self):
        for field in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"):
            with self.subTest(field=field), self.assertRaises(ValueError):
                ios_info_identity(self.info(**{field: "wrong"}), **self.expected)

    def test_android_manifest_reads_actual_identity(self):
        raw = b'<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.bilhealth.bodyintelligencelog" android:versionName="1.0.0" android:versionCode="33"/>'
        result = android_identity(raw, **(self.expected | {"build": "33"}))
        self.assertEqual(result["build"], "33")
        for old, new in ((b'bodyintelligencelog', b'wrong'), (b'1.0.0', b'2.0.0'), (b'"33"', b'"32"')):
            with self.subTest(old=old), self.assertRaises(ValueError):
                android_identity(raw.replace(old, new), **(self.expected | {"build": "33"}))

    def android_manifest(self, *permissions):
        declarations = "".join(
            f'<{tag} android:name="{name}" />' for tag, name in permissions
        )
        return (
            '<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
            f'package="{self.expected["package"]}" android:versionName="1.0.0" '
            f'android:versionCode="37">{declarations}</manifest>'
        ).encode("utf-8")

    def test_ordinary_android_receipt_binds_permissions_to_the_manifest_bytes(self):
        raw = self.android_manifest(
            ("uses-permission", "android.permission.INTERNET"),
            ("uses-permission-sdk-23", "android.permission.ACCESS_ADSERVICES_ATTRIBUTION"),
            ("permission", "com.google.android.gms.permission.AD_ID"),
        )
        result = android_identity(raw, **self.expected, require_no_advertising_id=True)
        self.assertEqual(result["manifest_sha256"], hashlib.sha256(raw).hexdigest())
        self.assertEqual(result["declared_permissions"], [
            "android.permission.ACCESS_ADSERVICES_ATTRIBUTION",
            "android.permission.INTERNET",
        ])
        self.assertEqual(result["advertising_id_permissions"], [])
        self.assertTrue(result["advertising_id_permissions_absent_required"])
        self.assertFalse(result["privacy_runtime_verified"])

    def test_ordinary_android_rejects_either_advertising_id_permission(self):
        for tag in ("uses-permission", "uses-permission-sdk-23", "uses-permission-sdk-m"):
            for name in (
                "com.google.android.gms.permission.AD_ID",
                "android.permission.ACCESS_ADSERVICES_AD_ID",
            ):
                with self.subTest(tag=tag, name=name):
                    raw = self.android_manifest((tag, name))
                    with self.assertRaisesRegex(ValueError, "Advertising ID permission"):
                        android_identity(raw, **self.expected, require_no_advertising_id=True)
                    existing = android_identity(raw, **self.expected)
                    self.assertEqual(existing["advertising_id_permissions"], [name])
                    self.assertFalse(existing["advertising_id_permissions_absent_required"])

    def test_ordinary_android_rejects_unresolved_permission_name(self):
        for name in ("", "@string/advertising_id_permission", " untrimmed"):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "permission name"):
                raw = self.android_manifest(("uses-permission", name))
                android_identity(raw, **self.expected, require_no_advertising_id=True)

    def scan(self, extras=None, privacy=True, info=None, require_ios_advertising_att=False):
        with tempfile.TemporaryDirectory() as work:
            path = pathlib.Path(work) / "candidate.ipa"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("Payload/Runner.app/Info.plist", info if info is not None else self.info())
                if privacy:
                    archive.writestr("Payload/Runner.app/PrivacyInfo.xcprivacy", plistlib.dumps({"NSPrivacyTracking": False}))
                for name, raw in (extras or {}).items():
                    archive.writestr(name, raw)
            return ios_archive(path, **self.expected, require_ios_advertising_att=require_ios_advertising_att)

    def test_archive_inventory_does_not_claim_runtime_or_signing(self):
        result = self.scan({"Payload/Runner.app/Frameworks/Example.framework/Info.plist": plistlib.dumps({"CFBundleIdentifier": "example.sdk", "CFBundleShortVersionString": "2.0"}),
                            "Payload/Runner.app/Frameworks/Example.framework/PrivacyInfo.xcprivacy": plistlib.dumps({"NSPrivacyTracking": True, "NSPrivacyTrackingDomains": ["fixture.invalid"]})})
        self.assertEqual(len(result["privacy_manifests"]), 2)
        self.assertTrue(any(x["declared_tracking"] for x in result["privacy_manifests"]))
        self.assertTrue(any(x["declared_tracking_domains"] == ["fixture.invalid"]
                            for x in result["privacy_manifests"]))
        self.assertFalse(result["privacy_runtime_verified"])
        self.assertFalse(result["static_linked_sdk_completeness_verified"])
        self.assertEqual(len(result["ipa_sha256"]), 64)

    def advertising_privacy_fixtures(self):
        locales = (
            "ar", "bn", "de", "en", "es", "fa", "fr", "hi", "id", "it", "ja", "ko", "ms",
            "nl", "pl", "pt-BR", "pt-PT", "ru", "th", "tr", "uk", "ur", "vi", "zh-Hans", "zh-Hant",
        )
        key = "NSUserTrackingUsageDescription"
        purpose = "Allow advertising measurement across apps."
        app_info = self.info(**{key: purpose, "GADApplicationIdentifier": "ca-app-pub-1234567890123456~1234567890"})
        extras = {
            f"Payload/Runner.app/{locale}.lproj/InfoPlist.strings":
            plistlib.dumps({key: purpose if locale == "en" else f"Localized fixture {locale}"},
                           fmt=plistlib.FMT_BINARY)
            for locale in locales
        }
        device_id = {"NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeDeviceID",
                     "NSPrivacyCollectedDataTypeTracking": True}
        extras["Payload/Runner.app/Frameworks/GoogleMobileAds.framework/PrivacyInfo.xcprivacy"] = (
            plistlib.dumps({"NSPrivacyCollectedDataTypes": [device_id]})
        )
        extras["Payload/Runner.app/Frameworks/UserMessagingPlatform.framework/PrivacyInfo.xcprivacy"] = (
            plistlib.dumps({"NSPrivacyCollectedDataTypes": []})
        )
        for name, version in (("GoogleMobileAds", "13.13.0"), ("UserMessagingPlatform", "3.1.0")):
            extras[f"Payload/Runner.app/Frameworks/{name}.framework/Info.plist"] = plistlib.dumps({
                "CFBundleIdentifier": f"com.google.{name}",
                "CFBundleShortVersionString": version,
                "CFBundleVersion": "1",
            })
        return app_info, extras, device_id

    def test_ios_advertising_inventory_binds_25_native_locales_and_sdk_declarations(self):
        info, extras, device_id = self.advertising_privacy_fixtures()
        result = self.scan(extras, info=info, require_ios_advertising_att=True)
        inventory = result["ios_advertising_privacy_inventory"]
        self.assertEqual(len(inventory["localized_att_info_plists_sha256"]), 25)
        sdks = inventory["native_advertising_sdks"]
        self.assertEqual(sdks["com.google.GoogleMobileAds"]["version"], "13.13.0")
        self.assertEqual(sdks["com.google.UserMessagingPlatform"]["version"], "3.1.0")
        self.assertTrue(all(len(item["privacy_manifest_sha256"]) == 64 for item in sdks.values()))
        self.assertEqual(inventory["advertising_sdk_device_id_declarations"], [device_id])
        self.assertFalse(result["privacy_runtime_verified"])
        self.assertFalse(result["app_privacy_console_reconciled"])

    def test_ios_advertising_gate_rejects_unresolved_application_id_and_missing_default_purpose(self):
        info, extras, _ = self.advertising_privacy_fixtures()
        for replacement, pattern in (
            ({"GADApplicationIdentifier": "$(BIL_ADMOB_IOS_APP_ID)"}, "application ID"),
            ({"NSUserTrackingUsageDescription": ""}, "default ATT purpose"),
        ):
            wrong = plistlib.dumps(plistlib.loads(info) | replacement)
            with self.subTest(replacement=replacement), self.assertRaisesRegex(ValueError, pattern):
                self.scan(extras, info=wrong, require_ios_advertising_att=True)

    def test_ios_advertising_gate_rejects_missing_locale_or_embedded_sdk_manifest(self):
        info, extras, _ = self.advertising_privacy_fixtures()
        for relative in (
            "zh-Hant.lproj/InfoPlist.strings",
            "Frameworks/UserMessagingPlatform.framework/PrivacyInfo.xcprivacy",
            "Frameworks/GoogleMobileAds.framework/PrivacyInfo.xcprivacy",
        ):
            case = dict(extras)
            case.pop(f"Payload/Runner.app/{relative}")
            with self.subTest(relative=relative), self.assertRaises(ValueError):
                self.scan(case, info=info, require_ios_advertising_att=True)

    def test_ios_advertising_gate_rejects_missing_or_unresolved_sdk_identity(self):
        info, extras, _ = self.advertising_privacy_fixtures()
        sdk_info = "Payload/Runner.app/Frameworks/GoogleMobileAds.framework/Info.plist"
        without_identity = dict(extras)
        without_identity.pop(sdk_info)
        with self.assertRaisesRegex(ValueError, "expected SDK identity"):
            self.scan(without_identity, info=info, require_ios_advertising_att=True)
        unresolved_version = dict(extras)
        unresolved_version[sdk_info] = plistlib.dumps(
            plistlib.loads(extras[sdk_info]) | {"CFBundleShortVersionString": "$(VERSION)"}
        )
        with self.assertRaisesRegex(ValueError, "resolved SDK version"):
            self.scan(unresolved_version, info=info, require_ios_advertising_att=True)

    def test_ios_advertising_gate_rejects_well_formed_locale_with_missing_or_stale_purpose(self):
        info, extras, _ = self.advertising_privacy_fixtures()
        for locale, values in (
            ("ar", {}),
            ("en", {"NSUserTrackingUsageDescription": "Different default text"}),
        ):
            case = dict(extras)
            case[f"Payload/Runner.app/{locale}.lproj/InfoPlist.strings"] = plistlib.dumps(values)
            with self.subTest(locale=locale), self.assertRaises(ValueError):
                self.scan(case, info=info, require_ios_advertising_att=True)

    def test_missing_app_privacy_manifest_fails(self):
        with self.assertRaises(ValueError):
            self.scan(privacy=False)

    def test_unsafe_archive_path_fails(self):
        with self.assertRaises(ValueError):
            self.scan({"../outside": b"invalid"})

    def test_ambiguous_top_level_app_fails(self):
        with self.assertRaises(ValueError):
            self.scan({"Payload/Other.app/Info.plist": self.info()})

    def test_invalid_privacy_boolean_fails(self):
        with self.assertRaises(ValueError):
            self.scan({"Payload/Runner.app/Resources.bundle/PrivacyInfo.xcprivacy": plistlib.dumps({"NSPrivacyTracking": "false"})})

    def test_tracking_domains_must_be_strings(self):
        with self.assertRaises(ValueError):
            self.scan({"Payload/Runner.app/Resources.bundle/PrivacyInfo.xcprivacy": plistlib.dumps({"NSPrivacyTrackingDomains": [7]})})


if __name__ == "__main__":
    unittest.main()
