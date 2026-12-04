#!/usr/bin/env python3
"""Read final iOS/Android artifact identity, never infer it from build inputs.

This does not verify signing, store processing, ATT runtime or reviewer access.
The iOS inventory records declared privacy information, not observed data flows.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import plistlib
import re
import xml.etree.ElementTree as ET
import zipfile

ANDROID = "{http://schemas.android.com/apk/res/android}"
ANDROID_PERMISSION_TAGS = {"uses-permission", "uses-permission-sdk-23", "uses-permission-sdk-m"}
ADVERTISING_ID_PERMISSIONS = {
    "com.google.android.gms.permission.AD_ID",
    "android.permission.ACCESS_ADSERVICES_AD_ID",
}


BIL_IOS_ATT_LOCALES = frozenset(
    "ar bn de en es fa fr hi id it ja ko ms nl pl pt-BR pt-PT ru th tr uk ur vi zh-Hans zh-Hant".split()
)
TRACKING_PURPOSE_KEY = "NSUserTrackingUsageDescription"
ADS_MANIFEST = "Frameworks/GoogleMobileAds.framework/PrivacyInfo.xcprivacy"
UMP_MANIFEST = "Frameworks/UserMessagingPlatform.framework/PrivacyInfo.xcprivacy"


def _expected_version(version: str, build: str) -> None:
    if not version or not build.isdecimal() or int(build) < 1:
        raise ValueError("Expected version/build are invalid")


def android_identity(
    raw: bytes,
    *,
    package: str,
    version: str,
    build: str,
    require_no_advertising_id: bool = False,
) -> dict:
    _expected_version(version, build)
    root = ET.fromstring(raw)
    if root.tag != "manifest":
        raise ValueError("Android evidence is not a manifest")
    actual = {"package": root.get("package"),
              "version": root.get(ANDROID + "versionName"),
              "build": root.get(ANDROID + "versionCode")}
    if actual != {"package": package, "version": version, "build": build}:
        raise ValueError("Final Android artifact identity mismatch")
    permission_names = [
        element.get(ANDROID + "name", "")
        for element in root
        if element.tag in ANDROID_PERMISSION_TAGS
    ]
    advertising_id_permissions = ADVERTISING_ID_PERMISSIONS.intersection(permission_names)
    if require_no_advertising_id:
        if any(not name or name != name.strip() or name.startswith(("@", "?"))
               for name in permission_names):
            raise ValueError("Final Android manifest contains an invalid or unresolved permission name")
        if advertising_id_permissions:
            raise ValueError(
                "Final Android manifest requests an Advertising ID permission: "
                + ", ".join(sorted(advertising_id_permissions))
            )
    return {"status": "FINAL_ARTIFACT_IDENTITY_PASS", "platform": "android",
            **actual, "signing_verified_by_this_check": False,
            "reviewer_access_verified": False,
            "manifest_sha256": hashlib.sha256(raw).hexdigest(),
            "declared_permissions": sorted(set(permission_names) - {""}),
            "advertising_id_permissions": sorted(advertising_id_permissions),
            "advertising_id_permissions_absent_required": require_no_advertising_id,
            "privacy_runtime_verified": False}


def ios_info_identity(raw: bytes, *, package: str, version: str, build: str) -> dict:
    _expected_version(version, build)
    info = plistlib.loads(raw)
    if not isinstance(info, dict):
        raise ValueError("Final iOS Info.plist is not a dictionary")
    actual = {"package": info.get("CFBundleIdentifier"),
              "version": info.get("CFBundleShortVersionString"),
              "build": info.get("CFBundleVersion")}
    if actual != {"package": package, "version": version, "build": build}:
        raise ValueError("Final iOS artifact identity mismatch")
    return {"status": "FINAL_ARTIFACT_IDENTITY_PASS", "platform": "ios",
            **actual, "signing_verified_by_this_check": False,
            "reviewer_access_verified": False,
            "att_usage_description_present": bool(info.get("NSUserTrackingUsageDescription")),
            "admob_app_id_present": bool(info.get("GADApplicationIdentifier"))}


def _ios_advertising_privacy_inventory(
    archive: zipfile.ZipFile,
    root: str,
    info: dict,
    manifests: list[dict],
    frameworks: list[dict],
) -> dict:
    app_id = info.get("GADApplicationIdentifier")
    if not isinstance(app_id, str) or not re.fullmatch(r"ca-app-pub-[0-9]{16}~[0-9]{10}", app_id):
        raise ValueError("Final iOS advertising application ID is missing or unresolved")
    purpose = info.get(TRACKING_PURPOSE_KEY)
    if not isinstance(purpose, str) or not purpose.strip():
        raise ValueError("Final iOS archive lacks its default ATT purpose text")
    localized = {}
    for locale in sorted(BIL_IOS_ATT_LOCALES):
        try:
            raw = archive.read(f"{root}{locale}.lproj/InfoPlist.strings")
        except KeyError as error:
            raise ValueError(f"Final iOS archive lacks the {locale} ATT locale") from error
        values = plistlib.loads(raw)
        localized_purpose = values.get(TRACKING_PURPOSE_KEY) if isinstance(values, dict) else None
        if not isinstance(localized_purpose, str) or not localized_purpose.strip():
            raise ValueError(f"Final iOS archive lacks ATT purpose text for {locale}")
        if locale == "en" and localized_purpose != purpose:
            raise ValueError("Final iOS default and English ATT purpose texts differ")
        localized[locale] = hashlib.sha256(raw).hexdigest()
    inventory = {item["path"]: item for item in manifests}
    framework_info = {item["path"]: item for item in frameworks}
    sdks = {}
    for manifest, expected_id in (
        (ADS_MANIFEST, "com.google.GoogleMobileAds"),
        (UMP_MANIFEST, "com.google.UserMessagingPlatform"),
    ):
        if manifest not in inventory:
            raise ValueError(f"Final iOS archive lacks advertising SDK manifest {manifest}")
        plist_path = manifest.removesuffix("PrivacyInfo.xcprivacy") + "Info.plist"
        framework = framework_info.get(plist_path)
        if framework is None or framework["bundle_id"] != expected_id:
            raise ValueError(f"Final iOS archive lacks expected SDK identity {expected_id}")
        version = framework["version"]
        if not isinstance(version, str) or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
            raise ValueError(f"Final iOS archive lacks a resolved SDK version for {expected_id}")
        sdks[expected_id] = {
            "version": version,
            "build": framework["build"],
            "privacy_manifest_sha256": inventory[manifest]["sha256"],
        }
    device_id_declarations = [
        entry
        for entry in inventory[ADS_MANIFEST]["declared_collected_data"]
        if isinstance(entry, dict)
        and entry.get("NSPrivacyCollectedDataType") == "NSPrivacyCollectedDataTypeDeviceID"
    ]
    return {
        "localized_att_info_plists_sha256": localized,
        "native_advertising_sdks": sdks,
        "advertising_sdk_device_id_declarations": device_id_declarations,
    }


def ios_archive(
    path: pathlib.Path, *, package: str, version: str, build: str,
    require_ios_advertising_att: bool = False,
) -> dict:
    with zipfile.ZipFile(path) as archive:
        names = [item.filename for item in archive.infolist() if not item.is_dir()]
        if len(names) != len(set(names)) or len(names) != len({x.casefold() for x in names}):
            raise ValueError("IPA has duplicate/case-colliding paths")
        for name in names:
            part = pathlib.PurePosixPath(name)
            if part.is_absolute() or ".." in part.parts or "\\" in name:
                raise ValueError("IPA has an unsafe path")
        app_infos = [name for name in names if len(pathlib.PurePosixPath(name).parts) == 3
                     and name.startswith("Payload/") and name.endswith(".app/Info.plist")]
        if len(app_infos) != 1:
            raise ValueError("IPA needs exactly one top-level app Info.plist")
        root = app_infos[0].removesuffix("Info.plist")
        result = ios_info_identity(archive.read(app_infos[0]), package=package,
                                   version=version, build=build)
        app_privacy = root + "PrivacyInfo.xcprivacy"
        if app_privacy not in names:
            raise ValueError("Final IPA app privacy manifest is missing")
        privacy = []
        frameworks = []
        for name in sorted(names):
            if not name.startswith(root):
                continue
            if name.endswith("/Info.plist") and ".framework/" in name:
                data = plistlib.loads(archive.read(name))
                if not isinstance(data, dict):
                    raise ValueError("Framework Info.plist is not a dictionary")
                frameworks.append({"path": name.removeprefix(root),
                                   "bundle_id": data.get("CFBundleIdentifier"),
                                   "version": data.get("CFBundleShortVersionString"),
                                   "build": data.get("CFBundleVersion")})
            if name.endswith("/PrivacyInfo.xcprivacy"):
                raw = archive.read(name)
                data = plistlib.loads(raw)
                if not isinstance(data, dict):
                    raise ValueError("Embedded privacy manifest is not a dictionary")
                tracking = data.get("NSPrivacyTracking")
                if tracking is not None and type(tracking) is not bool:
                    raise ValueError("Embedded NSPrivacyTracking is not Boolean")
                arrays = {}
                for key in ("NSPrivacyTrackingDomains", "NSPrivacyCollectedDataTypes",
                            "NSPrivacyAccessedAPITypes"):
                    value = data.get(key, [])
                    if not isinstance(value, list):
                        raise ValueError("Embedded privacy declaration is not an array")
                    arrays[key] = value
                if not all(isinstance(domain, str) for domain in arrays["NSPrivacyTrackingDomains"]):
                    raise ValueError("Embedded tracking domains contain a non-string")
                privacy.append({"path": name.removeprefix(root),
                                "sha256": hashlib.sha256(raw).hexdigest(),
                                "declared_tracking": tracking,
                                "declared_tracking_domains_count": len(arrays["NSPrivacyTrackingDomains"]),
                                "declared_tracking_domains": arrays["NSPrivacyTrackingDomains"],
                                "declared_collected_data": arrays["NSPrivacyCollectedDataTypes"],
                                "declared_required_reason_apis": arrays["NSPrivacyAccessedAPITypes"],
                                "additional_manifest_keys": sorted(set(data) - {
                                    "NSPrivacyTracking", "NSPrivacyTrackingDomains",
                                    "NSPrivacyCollectedDataTypes", "NSPrivacyAccessedAPITypes"})})
        if require_ios_advertising_att:
            result["ios_advertising_privacy_inventory"] = _ios_advertising_privacy_inventory(
                archive, root, plistlib.loads(archive.read(app_infos[0])), privacy, frameworks,
            )
        with path.open("rb") as handle:
            ipa_digest = hashlib.file_digest(handle, "sha256").hexdigest()
        result.update({"ipa_sha256": ipa_digest,
                       "frameworks": frameworks, "privacy_manifests": privacy,
                       "privacy_runtime_verified": False,
                       "app_privacy_console_reconciled": False,
                       "static_linked_sdk_completeness_verified": False,
                       "scope": "Final archive identity and declared manifest inventory only; not a privacy-compliance verdict"})
        return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--ipa", type=pathlib.Path)
    source.add_argument("--ios-info", type=pathlib.Path)
    source.add_argument("--android-manifest", type=pathlib.Path)
    parser.add_argument(
        "--require-no-advertising-id",
        action="store_true",
        help="Require both Advertising ID permissions to be absent from the final Android manifest",
    )
    parser.add_argument(
        "--require-ios-advertising-att",
        action="store_true",
        help="Check final IPA ATT purpose strings and the embedded advertising privacy inventory",
    )
    parser.add_argument("--package", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    args = parser.parse_args()
    if args.require_no_advertising_id and not args.android_manifest:
        parser.error("--require-no-advertising-id requires --android-manifest")
    if args.require_ios_advertising_att and not args.ipa:
        parser.error("--require-ios-advertising-att requires --ipa")
    expected = {"package": args.package, "version": args.version, "build": args.build}
    if args.ipa:
        result = ios_archive(args.ipa, **expected, require_ios_advertising_att=args.require_ios_advertising_att)
    elif args.ios_info:
        result = ios_info_identity(args.ios_info.read_bytes(), **expected)
    else:
        result = android_identity(
            args.android_manifest.read_bytes(),
            **expected,
            require_no_advertising_id=args.require_no_advertising_id,
        )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({key: result[key] for key in ("status", "platform", "package", "version", "build")}))


if __name__ == "__main__":
    main()
