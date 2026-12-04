#!/usr/bin/env python3
"""Select exact CocoaPods in a fresh job-local gem home; never change global gems."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

EXPECTED_VERSION = "1.17.0"
EXPECTED_XCODEPROJ_VERSION = "1.28.1"
GEM_ACTIVATION = f"""gem 'xcodeproj', '={EXPECTED_XCODEPROJ_VERSION}'
gem 'cocoapods', '={EXPECTED_VERSION}'
"""
POD_SHIM = f"""#!/usr/bin/env ruby
require 'rubygems'
{GEM_ACTIVATION}load Gem.bin_path('cocoapods', 'pod', '={EXPECTED_VERSION}')
"""
PROBE = """require 'json'; require 'rubygems'
""" + GEM_ACTIVATION + """
require 'cocoapods'; require 'xcodeproj'
puts JSON.generate({cocoapods_version: Pod::VERSION,
  xcodeproj_version: Xcodeproj::VERSION,
  cocoapods_gem_path: Gem.loaded_specs.fetch('cocoapods').full_gem_path,
  xcodeproj_gem_path: Gem.loaded_specs.fetch('xcodeproj').full_gem_path,
  ruby_version: RUBY_VERSION, ruby_platform: RUBY_PLATFORM,
  installed_gems: Gem::Specification.find_all.reject(&:default_gem?).map { |s|
    {name: s.name, version: s.version.to_s, platform: s.platform.to_s}
  },
  resolved_gems: Gem.loaded_specs.values.map { |s| {name: s.name, version: s.version.to_s} }.sort_by { |s| s[:name] }})
"""


def isolated_environment(original, root):
    env = dict(original)
    gem_home = str(root / "gems")
    env.update(GEM_HOME=gem_home, GEM_PATH=gem_home,
               PATH=str(root / "bin") + os.pathsep + original.get("PATH", ""))
    return env


def validate_probe(probe, root):
    if probe.get("cocoapods_version") != EXPECTED_VERSION:
        raise ValueError("Exact CocoaPods version was not selected")
    if probe.get("xcodeproj_version") != EXPECTED_XCODEPROJ_VERSION:
        raise ValueError("Exact Xcodeproj version was not selected")
    gem_home = (root / "gems").resolve()
    for key in ("cocoapods_gem_path", "xcodeproj_gem_path"):
        value = probe.get(key)
        if not isinstance(value, str) or not Path(value).resolve().is_relative_to(gem_home):
            raise ValueError("Selected dependency escaped the isolated gem home")
    pins = {"cocoapods": EXPECTED_VERSION, "xcodeproj": EXPECTED_XCODEPROJ_VERSION}
    inventory = {}
    for field, columns in (("resolved_gems", ("name", "version")),
                           ("installed_gems", ("name", "version", "platform"))):
        rows = probe.get(field)
        if not isinstance(rows, list) or not rows or not all(
            isinstance(row, dict) and set(row) == set(columns)
            and all(isinstance(row[column], str) and row[column] for column in columns)
            for row in rows
        ):
            raise ValueError("Invalid public Ruby gem inventory: " + field)
        ordered = sorted(rows, key=lambda row: tuple(row[column] for column in columns))
        if len({tuple(row[column] for column in columns) for row in ordered}) != len(rows):
            raise ValueError("Duplicate public Ruby gems: " + field)
        for name, version in pins.items():
            if {row["version"] for row in ordered if row["name"] == name} != {version}:
                raise ValueError("Public Ruby gem inventory does not match " + name)
        inventory[field] = ordered
    for field in ("ruby_version", "ruby_platform"):
        value = probe.get(field)
        if not isinstance(value, str) or not value:
            raise ValueError("Missing Ruby identity: " + field)
        inventory[field] = value
    return inventory


def _write_receipt(output, receipt):
    target = Path(output)
    target.parent.mkdir(parents=True, exist_ok=True)
    descriptor, name = tempfile.mkstemp(prefix=".bil-cocoapods-receipt-", suffix=".tmp", dir=target.parent)
    temporary = Path(name)
    try:
        with os.fdopen(descriptor, "wb") as file:
            file.write((json.dumps(receipt, sort_keys=True, indent=2) + "\n").encode("utf-8"))
        os.replace(temporary, target)
    finally:
        try:
            temporary.unlink(missing_ok=True)
        except OSError:
            pass


def _failure_exit_code(error):
    if isinstance(error, subprocess.TimeoutExpired):
        return 124
    if isinstance(error, subprocess.CalledProcessError):
        code = error.returncode
        if isinstance(code, int) and code != 0:
            code = code if code > 0 else 128 - code
            if code <= 255:
                return code
    return 1


def _failure_receipt(stage, error):
    # Never copy an exception message, environment, command, stdout or stderr.
    receipt = {"schema": "bil.qa.isolated-cocoapods-installation.v1",
               "status": "FAIL", "stage": stage,
               "exit_code": _failure_exit_code(error),
               "error_type": type(error).__name__}
    if isinstance(error, subprocess.CalledProcessError):
        receipt["subprocess_exit_code"] = error.returncode
    if isinstance(error, subprocess.TimeoutExpired):
        receipt["timed_out"] = True
    return receipt


def install(output, *, expected_inventory_sha256=None, run=subprocess.run, environ=None):
    stage = "preflight"
    try:
        _write_receipt(output, {"schema": "bil.qa.isolated-cocoapods-installation.v1",
                                "status": "IN_PROGRESS", "stage": stage, "exit_code": None})
        if expected_inventory_sha256 is not None and not re.fullmatch(
            r"[0-9a-f]{64}", expected_inventory_sha256
        ):
            raise ValueError("Expected Ruby gem inventory must be a SHA-256 digest")
        original = dict(os.environ if environ is None else environ)
        for key in ("RUNNER_TEMP", "GITHUB_ENV", "GITHUB_PATH"):
            if not original.get(key) or "\n" in original[key] or "\r" in original[key]:
                raise ValueError("Actual safe GitHub job paths are required: " + key)
        runner_temp = Path(original["RUNNER_TEMP"]).resolve()
        if not runner_temp.is_dir():
            raise ValueError("Actual runner temporary directory missing")
        # Existing Bundler activation can pre-load another CocoaPods dependency graph.
        if original.get("BUNDLE_GEMFILE") or original.get("BUNDLE_BIN_PATH"):
            raise ValueError("Unexpected active Bundler environment")
        ruby = shutil.which("ruby", path=original.get("PATH"))
        gem = shutil.which("gem", path=original.get("PATH"))
        if not ruby or not gem:
            raise ValueError("Existing runner Ruby and RubyGems are required")
        root = Path(tempfile.mkdtemp(prefix=f"bil-cocoapods-{EXPECTED_VERSION}-", dir=runner_temp))
        (root / "gems").mkdir()
        (root / "bin").mkdir()
        env = isolated_environment(original, root)
        stage = "gem_install"
        for name, version in (("xcodeproj", EXPECTED_XCODEPROJ_VERSION),
                              ("cocoapods", EXPECTED_VERSION)):
            run([gem, "install", name, "--norc", "--version", version,
                 "--no-document", "--remote", "--clear-sources", "--source", "https://rubygems.org",
                 "--install-dir", env["GEM_HOME"], "--bindir", str(root / "bin")],
                env=env, check=True, timeout=600)
        stage = "pod_shim"
        pod = root / "bin" / "pod"
        # Exact activation prevents a newer preinstalled version taking over.
        pod.write_text(POD_SHIM)
        pod.chmod(0o755)
        stage = "dependency_probe"
        completed = run([ruby, "-e", PROBE], env=env, capture_output=True, text=True,
                        check=True, timeout=90)
        if len(completed.stdout) > 64 * 1024:
            raise ValueError("Unexpected dependency version output")
        probe = json.loads(completed.stdout)
        stage = "dependency_validation"
        inventory = validate_probe(probe, root)
        inventory_raw = json.dumps(inventory, sort_keys=True, separators=(",", ":")).encode("utf-8")
        inventory_sha256 = hashlib.sha256(inventory_raw).hexdigest()
        if expected_inventory_sha256 is not None and inventory_sha256 != expected_inventory_sha256:
            raise ValueError("Resolved Ruby gem inventory differs from the reviewed digest")
        stage = "pod_version"
        version = run([str(pod), "--version"], env=env, capture_output=True, text=True,
                      check=True, timeout=90).stdout.strip()
        stage = "pod_version_validation"
        if version != EXPECTED_VERSION:
            raise ValueError("Isolated pod executable did not select exact CocoaPods version")
        # Publish only after all real probes pass. A failed export is not PASS.
        stage = "environment_export"
        with Path(original["GITHUB_ENV"]).open("a") as file:
            file.write("GEM_HOME=" + env["GEM_HOME"] + "\nGEM_PATH=" + env["GEM_PATH"] + "\n")
        with Path(original["GITHUB_PATH"]).open("a") as file:
            file.write(str(root / "bin") + "\n")
        receipt = {"schema": "bil.qa.isolated-cocoapods-installation.v1",
                   "status": "PASS", "stage": "completed", "exit_code": 0,
                   "cocoapods_version": version,
                   "xcodeproj_version": probe["xcodeproj_version"],
                   **inventory,
                   "gem_inventory_sha256": inventory_sha256,
                   "reviewed_gem_inventory_matched": expected_inventory_sha256 is not None,
                   "global_gem_directories_modified": False,
                   "cocoapods_and_xcodeproj_inside_fresh_job_gem_home": True,
                   "pod_shim_sha256": hashlib.sha256(pod.read_bytes()).hexdigest()}
        stage = "receipt_publication"
        _write_receipt(output, receipt)
        print(json.dumps({"cocoapods_version": version,
                          "xcodeproj_version": receipt["xcodeproj_version"],
                          "isolated_installation_verified": True}))
        return receipt
    except Exception as error:
        try:
            _write_receipt(output, _failure_receipt(stage, error))
        except Exception:
            print('{"status":"FAIL","receipt_write_failed":true}', file=sys.stderr)
        raise


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True)
    parser.add_argument("--expected-inventory-sha256",
                        help="Fail before selecting CocoaPods if its complete gem inventory differs")
    args = parser.parse_args()
    try:
        install(args.output, expected_inventory_sha256=args.expected_inventory_sha256)
    except Exception as error:
        print(json.dumps({"status": "FAIL", "exit_code": _failure_exit_code(error)}), file=sys.stderr)
        raise SystemExit(_failure_exit_code(error)) from None
