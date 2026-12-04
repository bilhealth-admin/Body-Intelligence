"""Prepare pinned Android plugin repairs without changing the shared pub cache.

Run after ``flutter pub get``, before native project configuration. Copies keep
the complete upstream package, including Dart, other platforms, assets and
licenses. Unsupported versions, altered anchors and unowned outputs fail closed.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import stat
import tempfile
from pathlib import Path
from urllib.parse import urljoin, urlsplit
from urllib.request import url2pathname


RECIPE = "bil-android-policy-plugin-overrides-v1"
MARKER = ".bil-android-policy-overlay.json"
OVERLAY = Path(".dart_tool/bil-android-policy-overrides")
# Android Gradle Plugin writes ABI/CMake intermediates inside the jni package.
# They are build output, not upstream source, and must not enter the overlay copy
# or source provenance digest.
GENERATED_ANDROID_OUTPUT_DIRS = frozenset({"android/.cxx"})
CAMERA = "android/src/main/java/io/flutter/plugins/camerax/CameraXLibrary.g.kt"
SCANNER = "android/src/main/kotlin/dev/steenbakker/mobile_scanner/MobileScanner.kt"
LENS = "android/src/main/kotlin/dev/steenbakker/mobile_scanner/MobileScannerCameraLensSelector.kt"
ADS = "android/build.gradle"
NOTIFICATIONS = "android/src/main/java/com/dexterous/flutterlocalnotifications/FlutterLocalNotificationsPlugin.java"
RECEIVER = "android/src/main/java/com/dexterous/flutterlocalnotifications/ScheduledNotificationReceiver.java"
JNI_CMAKE = "src/CMakeLists.txt"
SECURE_STORAGE = "android/src/main/java/com/it_nomads/fluttersecurestorage/FlutterSecureStorage.java"
SPECS = {
    "camera_android_camerax": ("0.7.6+4", {
        CAMERA: "f96be90b8b366619b4685177f4cc0d35ec5981bcb50ba68d5e0d046f5cbf979c",
    }),
    "mobile_scanner": ("7.5.0", {
        SCANNER: "25a8903516848085c83ae93e3473bc58a8d724b2ac58e76457eb66f6e860990a",
        LENS: "42d3a542d853a2db7242c605fa56626f770188159f77222755f660b68b32b3d7",
    }),
    "google_mobile_ads": ("9.2.0", {
        ADS: "0af93887703e87dde69a95fa9ec2c6aa431b4b7d3d4006f796952685aa7d980d",
    }),
    "flutter_local_notifications": ("23.0.4", {
        NOTIFICATIONS: "af1839a916b7b8c7dcc60568f4f9845476797153d20d3182c024cf65edd14bc0",
        RECEIVER: "e2037fb296aa0900a1eef65111a78b2331b3c65cddb276b3c54f78c152e3814c",
    }),
    "flutter_secure_storage": ("11.2.0", {
        SECURE_STORAGE: "fe83c8fe978f0bc4e66a8cfe33d020b484683fe837a3e53fd6945a2cba758ed3",
    }),
    "jni": ("1.2.1", {
        JNI_CMAKE: "14eb8b434dbd454ce0f9eec04875a49c28cdc501e1c74340bd9ea68fe7762063",
    }),
}

# SHA-256 of the sorted file-hash inventory from each pubspec.lock archive.
# inventory() excludes the existing Gradle-generated android/.cxx directory.
UPSTREAM_TREE_SHA256 = {
    "camera_android_camerax": "003bb5abc034bbaace99aed16391d1cb86fe03028f0af6b71d7688995f238abc",
    "mobile_scanner": "d38efa3021e4f1d0da4d57a64d5a7e2ce14fc02c8e1f884181e8fd4b39e9448c",
    "google_mobile_ads": "ebe4e3e319bedd0c5061a189225adf26b4df5353c8af7ae2d054a50ce21f9cd0",
    "flutter_local_notifications": "c6d6eebe4e00c022226a98d455572a8c3af574c3d02c4e070b9a7c71defa9c36",
    "flutter_secure_storage": "b6e2a6f5863dc30efdb0d4e75e764c02b4fbf17ffff60d6add3de39ac588266a",
    "jni": "65f6813feef9184d601061e9fc97074022ecb0b7bdb8149f2777bb32d9226dc8",
}


class OverlayError(ValueError):
    """A prerequisite or provenance check failed; no fallback is permitted."""


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _linked(path: Path) -> bool:
    return path.is_symlink() or getattr(path, "is_junction", lambda: False)()


def _validate_regular_tree(root: Path) -> None:
    """Reject links and special entries even inside ignored generated output."""
    pending = [root]
    while pending:
        directory = pending.pop()
        if _linked(directory):
            raise OverlayError(f"Linked package directory is forbidden: {directory}")
        for entry in sorted(directory.iterdir()):
            if _linked(entry):
                raise OverlayError(f"Linked package entry is forbidden: {entry}")
            if entry.is_dir():
                pending.append(entry)
            elif not entry.is_file():
                raise OverlayError(f"Non-regular package entry is forbidden: {entry}")


def inventory(root: Path) -> dict[str, str]:
    """Hash all regular files; never follow source or destination links."""
    result = {}
    pending = [root]
    while pending:
        directory = pending.pop()
        if _linked(directory):
            raise OverlayError(f"Linked package directory is forbidden: {directory}")
        for entry in sorted(directory.iterdir()):
            if _linked(entry):
                raise OverlayError(f"Linked package entry is forbidden: {entry}")
            if entry.is_dir():
                relative = entry.relative_to(root).as_posix()
                if relative in GENERATED_ANDROID_OUTPUT_DIRS:
                    _validate_regular_tree(entry)
                    continue
                pending.append(entry)
            elif entry.is_file():
                result[entry.relative_to(root).as_posix()] = sha256(entry.read_bytes())
            else:
                raise OverlayError(f"Non-regular package entry is forbidden: {entry}")
    return dict(sorted(result.items()))


def _ignore_generated_android_outputs(source: Path):
    source = source.resolve()

    def ignore(directory: str, names: list[str]) -> set[str]:
        if Path(directory).resolve() != source / "android":
            return set()
        return {
            name for name in names
            if Path("android", name).as_posix() in GENERATED_ANDROID_OUTPUT_DIRS
        }

    return ignore


def _once(text: str, old: str, new: str, label: str) -> str:
    if text.count(old) != 1:
        raise OverlayError(f"Expected exactly one source anchor: {label}")
    return text.replace(old, new, 1)


def patch(relative: str, data: bytes) -> bytes:
    text = data.decode("utf-8")
    interop = (
        "@androidx.annotation.OptIn(\n"
        "    markerClass = [androidx.camera.camera2.interop.ExperimentalCamera2Interop::class]\n"
        ")\n"
    )
    if relative == CAMERA:
        for declaration in (
            "private class CameraXLibraryPigeonProxyApiBaseCodec(",
            "abstract class PigeonApiCaptureRequestOptions(",
            "abstract class PigeonApiCamera2CameraControl(",
            "abstract class PigeonApiCamera2CameraInfo(",
        ):
            text = _once(text, declaration, interop + declaration, declaration)
    elif relative == SCANNER:
        annotation = (
            "@androidx.annotation.OptIn(\n"
            "    markerClass = [\n"
            "        androidx.camera.lifecycle.ExperimentalCameraProviderConfiguration::class,\n"
            "        androidx.camera.core.ExperimentalGetImage::class\n"
            "    ]\n)\n"
        )
        text = _once(text, "class MobileScanner(", annotation + "class MobileScanner(", SCANNER)
        text = _once(
            text,
            "@VisibleForTesting internal val inputImageFactory:",
            "@get:VisibleForTesting internal val inputImageFactory:",
            SCANNER,
        )
    elif relative == LENS:
        text = _once(text, "object MobileScannerCameraLensSelector {",
                     interop + "object MobileScannerCameraLensSelector {", LENS)
    elif relative == ADS:
        anchor = "        implementation 'androidx.constraintlayout:constraintlayout:2.2.2'"
        text = _once(text, anchor,
                     "        implementation 'androidx.appcompat:appcompat:1.7.1'\n" + anchor, ADS)
    elif relative == NOTIFICATIONS:
        old = """    if (notificationDetails.tag != null) {
      notificationManagerCompat.notify(
          notificationDetails.tag, notificationDetails.id, notification);
    } else {
      notificationManagerCompat.notify(notificationDetails.id, notification);
    }"""
        new = """    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
        && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED) {
      Log.w(TAG, "Notification not posted: POST_NOTIFICATIONS permission is not granted.");
      return;
    }
    try {
      if (notificationDetails.tag != null) {
        notificationManagerCompat.notify(
            notificationDetails.tag, notificationDetails.id, notification);
      } else {
        notificationManagerCompat.notify(notificationDetails.id, notification);
      }
    } catch (SecurityException exception) {
      // Permission can be withdrawn after the runtime check, before Binder delivery.
      Log.w(TAG, "Notification permission changed before delivery.", exception);
    }"""
        text = _once(text, old, new, NOTIFICATIONS)
    elif relative == RECEIVER:
        old = "      notificationManager.notify(notificationId, notification);"
        new = """      if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.TIRAMISU
          || androidx.core.content.ContextCompat.checkSelfPermission(
                  context, android.Manifest.permission.POST_NOTIFICATIONS)
              == android.content.pm.PackageManager.PERMISSION_GRANTED) {
        try {
          notificationManager.notify(notificationId, notification);
        } catch (SecurityException exception) {
          // Preserve cache cleanup and recurring schedules when permission changes.
          Log.w(TAG, "Notification permission changed before delivery.", exception);
        }
      } else {
        Log.w(TAG, "Notification not posted: POST_NOTIFICATIONS permission is not granted.");
      }"""
        text = _once(text, old, new, RECEIVER)
    elif relative == SECURE_STORAGE:
        old = """                public void onSuccess(BiometricPrompt.AuthenticationResult result) {
                    try {
                        StorageCipher freshCipher = storageCipherFactory.getCurrentStorageCipher(context, result.getCryptoObject().getCipher());
                        callback.onSuccess(freshCipher);
                    } catch (Exception e) {
                        if (isRetryAfterRecovery) {"""
        new = """                public void onSuccess(BiometricPrompt.AuthenticationResult result) {
                    Cipher operationCipher = cipher;
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        BiometricPrompt.CryptoObject crypto = result == null ? null : result.getCryptoObject();
                        operationCipher = crypto == null ? null : crypto.getCipher();
                    }
                    if (operationCipher == null) {
                        callback.onError(new IllegalStateException("Secure storage did not receive a usable cipher"));
                        return;
                    }
                    try {
                        StorageCipher freshCipher = storageCipherFactory.getCurrentStorageCipher(context, operationCipher);
                        callback.onSuccess(freshCipher);
                    } catch (Exception e) {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || isRetryAfterRecovery) {"""
        text = _once(text, old, new, SECURE_STORAGE)
    elif relative == JNI_CMAKE:
        text = _once(
            text,
            'target_link_options(jni PRIVATE "-Wl,-z,max-page-size=16384")',
            'target_link_options(jni PRIVATE\n'
            '    "-Wl,-z,max-page-size=16384"\n'
            '    "-Wl,-z,common-page-size=16384"\n'
            ')',
            JNI_CMAKE,
        )
    else:
        raise OverlayError(f"Unknown source patch: {relative}")
    return text.encode("utf-8")


def _root_from_uri(config: Path, uri: str) -> Path:
    parsed = urlsplit(urljoin(config.as_uri(), uri))
    if parsed.scheme != "file" or parsed.netloc not in ("", "localhost") or parsed.query or parsed.fragment:
        raise OverlayError("Package root must be a local file URI without query or fragment")
    return Path(url2pathname(parsed.path)).resolve()


def _json_bytes(value: object) -> bytes:
    return (json.dumps(value, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8")


def _read_json(path: Path) -> dict:
    try:
        if _linked(path):
            raise OverlayError(f"Linked metadata is forbidden: {path}")
        value = json.loads(path.read_bytes())
        if not isinstance(value, dict):
            raise OverlayError(f"Expected metadata object: {path}")
        return value
    except (OSError, json.JSONDecodeError) as error:
        raise OverlayError(f"Cannot read metadata {path}: {error}") from error


def _original(name: str, root: Path) -> dict[str, str]:
    version, anchors = SPECS[name]
    pubspec = (root / "pubspec.yaml").read_text(encoding="utf-8")
    for key, expected in (("name", name), ("version", version)):
        values = re.findall(rf"^{key}:\s*['\"]?([^'\"\s#]+)['\"]?\s*$", pubspec, re.MULTILINE)
        if values != [expected]:
            raise OverlayError(f"Unsupported {name} {key}: expected {expected}")
    files = inventory(root)
    if MARKER in files:
        raise OverlayError("An overlay cannot be used as its own upstream source")
    if sha256(_json_bytes(files)) != UPSTREAM_TREE_SHA256[name]:
        raise OverlayError(f"Original package inventory SHA-256 mismatch: {name}")
    for relative, expected in anchors.items():
        if files.get(relative) != expected:
            raise OverlayError(f"Original source SHA-256 mismatch: {name}/{relative}")
        patch(relative, (root / relative).read_bytes())
    return files


def _expected_marker(name: str, source: Path, files: dict[str, str]) -> dict:
    return {
        "recipe": RECIPE, "name": name, "version": SPECS[name][0],
        "source_uri": source.as_uri() + "/", "source_files_sha256": files,
        "patched_files_sha256": {
            relative: sha256(patch(relative, (source / relative).read_bytes()))
            for relative in SPECS[name][1]
        },
    }


def _verify_copy(destination: Path, marker: dict) -> None:
    if _read_json(destination / MARKER) != marker:
        raise OverlayError(f"Overlay provenance mismatch: {destination}")
    expected = {**marker["source_files_sha256"], **marker["patched_files_sha256"]}
    actual = inventory(destination)
    actual.pop(MARKER, None)
    if actual != expected:
        raise OverlayError(f"Overlay changed or incomplete: {destination}")


def prepare(project_root: Path) -> dict:
    project = project_root.resolve()
    config = project / ".dart_tool/package_config.json"
    metadata = project / ".flutter-plugins-dependencies"
    base = project / OVERLAY
    for path in (project / ".dart_tool", base):
        if _linked(path):
            raise OverlayError(f"Linked overlay parent is forbidden: {path}")
    config_data, metadata_data = _read_json(config), _read_json(metadata)
    entries = config_data.get("packages")
    platforms = metadata_data.get("plugins")
    if not isinstance(entries, list) or not isinstance(platforms, dict):
        raise OverlayError("Malformed Flutter discovery metadata")
    plan = []
    for name, (version, _) in SPECS.items():
        matching = [entry for entry in entries if entry.get("name") == name]
        if len(matching) != 1:
            raise OverlayError(f"Expected one resolved package entry: {name}")
        destination = base / f"{name}-{version}"
        if _linked(destination):
            raise OverlayError(f"Linked overlay destination is forbidden: {destination}")
        source = _root_from_uri(config, matching[0]["rootUri"])
        if source == destination:
            saved = _read_json(destination / MARKER)
            if saved.get("recipe") != RECIPE or saved.get("name") != name:
                raise OverlayError(f"Unowned resolved overlay: {name}")
            source = _root_from_uri(config, saved["source_uri"])
        if source == base or base in source.parents:
            raise OverlayError("Upstream package must be outside managed overlays")
        files = _original(name, source)
        marker = _expected_marker(name, source, files)
        if destination.exists():
            _verify_copy(destination, marker)
        android = [entry for entry in platforms.get("android", []) if entry.get("name") == name]
        if len(android) != 1:
            raise OverlayError(f"Expected one Android plugin entry: {name}")
        # Reject stale discovery roots before rewriting either metadata file.
        for platform_entries in platforms.values():
            for entry in platform_entries:
                if entry.get("name") == name:
                    old = Path(entry["path"]).resolve()
                    if old not in (source, destination):
                        raise OverlayError(f"Flutter discovery root mismatch: {name}")
        plan.append((name, source, destination, marker, matching[0]))

    # No shared source is written. Staging directories are new and task-owned;
    # unexpected or incomplete pre-existing outputs are never removed or reset.
    base.mkdir(parents=True, exist_ok=True)
    for name, source, destination, marker, entry in plan:
        if not destination.exists():
            stage = Path(tempfile.mkdtemp(prefix=f".{name}-", dir=base))
            package = stage / "package"
            shutil.copytree(
                source,
                package,
                copy_function=shutil.copy2,
                ignore=_ignore_generated_android_outputs(source),
            )
            if inventory(package) != marker["source_files_sha256"]:
                raise OverlayError(f"Source changed while copying: {name}")
            for relative in SPECS[name][1]:
                path = package / relative
                path.chmod(path.stat().st_mode | stat.S_IWUSR)
                path.write_bytes(patch(relative, path.read_bytes()))
            (package / MARKER).write_bytes(_json_bytes(marker))
            _verify_copy(package, marker)
            package.rename(destination)
            stage.rmdir()
        entry["rootUri"] = destination.as_uri() + "/"
        for platform_entries in platforms.values():
            for plugin in platform_entries:
                if plugin.get("name") == name:
                    plugin["path"] = str(destination) + os.sep

    # Validate all outputs once more before publishing the two discovery files.
    for _, _, destination, marker, _ in plan:
        _verify_copy(destination, marker)
    originals = {config: config.read_bytes(), metadata: metadata.read_bytes()}
    staged = {}
    try:
        for target, data in ((config, config_data), (metadata, metadata_data)):
            with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as temporary:
                temporary.write(_json_bytes(data))
                staged[target] = Path(temporary.name)
        for target, temporary in staged.items():
            os.replace(temporary, target)
    except BaseException:
        # Restore only the exact two generated discovery files owned by this call.
        for target, data in originals.items():
            target.write_bytes(data)
        raise
    finally:
        for temporary in staged.values():
            temporary.unlink(missing_ok=True)
    return {
        "recipe": RECIPE, "plugins": {
            name: {"version": SPECS[name][0], "original_files_sha256": SPECS[name][1],
                   "source_tree_sha256": sha256(_json_bytes(marker["source_files_sha256"])),
                   "destination": str(destination)}
            for name, _, destination, marker, _ in plan
        }, "shared_pub_cache_modified": False,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project-root", type=Path, default=Path.cwd())
    args = parser.parse_args(argv)
    try:
        result = prepare(args.project_root)
        # Only the real source checkout CLI can install the reviewed CI init.
        if (os.environ.get("GITHUB_ACTIONS") == "true"
                and args.project_root.resolve() == Path(__file__).resolve().parents[2]):
            from install_ci_gradle_mirror import install
            result["ci_repository_init"] = install(args.project_root.resolve())
        print(json.dumps(result, ensure_ascii=False, sort_keys=True))
    except (OverlayError, OSError, KeyError, TypeError, ValueError) as error:
        parser.exit(2, f"ANDROID_POLICY_PLUGIN_OVERLAYS=FAIL: {error}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
