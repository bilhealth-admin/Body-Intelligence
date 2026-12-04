#!/usr/bin/env python3
"""Use only BIL's ordinary guest UI to change the switcher preview preference."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

from verify_android_protected_startup import focused_window_protection

REPO = "bilhealth-admin/Body-Intelligence"
PACKAGE = "com.bilhealth.bodyintelligencelog"
OFFLINE_SCOPE = "supabase=false payments=false ads=false community=false push=false"
PREVIEW = "Hide app preview in the app switcher"
REVIEW = "I understand these are educational estimates, not medical advice or guaranteed results."
BOUNDS = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")


class UiStop(Exception):
    pass


def require(condition, message):
    if not condition:
        raise UiStop(message)


def invoke(command, timeout=15):
    result = subprocess.run(
        command, capture_output=True, text=True, encoding="utf-8", errors="replace",
        timeout=timeout, check=False,
    )
    require(result.returncode == 0, "A pinned host or emulator command failed.")
    return result.stdout


def direct_file(path):
    require(path.is_file() and path.resolve() == path.absolute(),
            "An original lane evidence file is missing or redirected.")
    return path


def file_sha(path):
    with direct_file(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def normalize(value):
    return " ".join(value.split()).casefold()


def mentioned(node, label):
    # Flutter merges titles and subtitle labels into a newline-separated node.
    return any(
        normalize(line) == normalize(label)
        for key in ("text", "content-desc")
        for line in node.get(key, "").splitlines()
    )


def geometry(node):
    match = BOUNDS.fullmatch(node.get("bounds", ""))
    if match is None:
        return None
    left, top, right, bottom = map(int, match.groups())
    return (left, top, right, bottom) if right > left and bottom > top else None


class GuestUi:
    def __init__(self, args):
        self.args = args
        self.visited = []
        self.receipt = None
        self.device_ui_dump = None
        home = Path(os.environ["ANDROID_HOME"]).resolve(strict=True)
        adb = direct_file(home / "platform-tools" / "adb")
        self.base = [str(adb), "-H", "127.0.0.1", "-P", "5037"]
        self.owned = [*self.base, "-s", args.serial]

    def adb(self, *args):
        return invoke([*self.owned, *args])

    def window(self):
        dump = self.adb("shell", "dumpsys", "window", "-a")
        try:
            _, secure = focused_window_protection(dump, self.args.api)
        except ValueError as error:
            raise UiStop(str(error)) from error
        return secure

    def owned_preflight(self):
        args = self.args
        require(not any(os.environ.get(key) for key in (
            "ADB_SERVER_SOCKET", "ANDROID_ADB_SERVER_ADDRESS", "ANDROID_ADB_SERVER_PORT",
        )), "An alternate ADB server is configured.")
        require(re.fullmatch(r"emulator-\d{4,5}", args.serial)
                and re.fullmatch(r"[A-Za-z0-9_.-]{1,40}", args.owned_avd),
                "Invalid owned emulator or AVD selector.")
        root = Path.cwd().resolve()
        require(Path(os.environ.get("GITHUB_WORKSPACE", "")).resolve() == root
                and invoke(["git", "rev-parse", "HEAD"]).strip() == args.expected_source,
                "Exact reviewed app checkout is required.")
        evidence = root / "artifacts" / "release" / "android_emulator_smoke" / f"api-{args.api}"
        require(args.preinstall_packages.absolute() == evidence / "preinstall-packages.txt"
                and args.apk.absolute() == root / "build/app/outputs/flutter-apk/app-debug.apk"
                and direct_file(evidence / "api-level.txt").read_text().strip() == str(args.api)
                and not direct_file(args.preinstall_packages).read_text().strip()
                and not direct_file(evidence / "preinstall-packages-errors.txt").read_text().strip(),
                "No clean-install evidence from the original startup lane.")
        output = args.evidence_dir.absolute()
        require(output.resolve() == output and output.is_relative_to(evidence) and output != evidence,
                "Only the caller-owned startup evidence subdirectory may hold the receipt.")
        self.receipt = output / "guest-preview-preference.json"
        require(not self.receipt.exists() and not self.receipt.is_symlink(),
                "A guest preview receipt already exists for this lane.")
        scope = direct_file(evidence / "test-scope.txt").read_text().splitlines()
        for line in (
            f"source_sha={args.expected_source}", "build_number=33", OFFLINE_SCOPE,
            "apk_sha256=" + file_sha(args.apk),
        ):
            require(scope.count(line) == 1, "Offline debug APK lineage did not match.")
        devices = invoke([*self.base, "devices", "-l"]).splitlines()[1:]
        devices = [line.split() for line in devices if line.strip()]
        require(len(devices) == 1 and devices[0][:2] == [args.serial, "device"],
                "Expected exactly the declared online emulator and no other devices.")
        names = [line.strip() for line in self.adb("emu", "avd", "name").splitlines() if line.strip()]
        require(names == [args.owned_avd, "OK"], "Live AVD does not match the owned lane.")
        for key, value in (
            ("ro.kernel.qemu", "1"), ("ro.build.version.sdk", str(args.api)),
            ("ro.product.cpu.abi", "x86_64"), ("sys.boot_completed", "1"),
        ):
            require(self.adb("shell", "getprop", key).strip() == value,
                    "Live emulator property did not match the reviewed lane.")
        package = self.adb("shell", "dumpsys", "package", PACKAGE)
        require(re.search(r"\b(?:pkgFlags|flags)=\[[^\]\r\n]*\bDEBUGGABLE\b", package),
                "The actual installed BIL package is not the expected debug install.")
        require(self.window(), "This phase requires the original protected app surface.")
        run_id = os.environ.get("GITHUB_RUN_ID", "")
        attempt = os.environ.get("GITHUB_RUN_ATTEMPT", "")
        require(re.fullmatch(r"[1-9][0-9]{0,14}", run_id)
                and re.fullmatch(r"[1-9][0-9]{0,4}", attempt),
                "Original hosted run and attempt are required for owned diagnostic scratch.")
        self.device_ui_dump = f"/sdcard/bil-qa-preview-{run_id}-{attempt}-{args.api}.xml"

    def read(self, allow_keyboard=False):
        self.window()
        with tempfile.TemporaryDirectory(prefix="bil-qa-preview-") as tmp:
            local_xml = Path(tmp) / "hierarchy.xml"
            try:
                self.adb("shell", "uiautomator", "dump", self.device_ui_dump)
                self.adb("pull", self.device_ui_dump, str(local_xml))
            finally:
                self.adb("shell", "rm", "-f", self.device_ui_dump)
            require(0 < direct_file(local_xml).stat().st_size <= 750_000,
                    "Expected a bounded fresh hierarchy from the owned diagnostic path.")
            try:
                tree = ET.parse(local_xml).getroot()
            except ET.ParseError as error:
                raise UiStop("The owned emulator returned an invalid hierarchy.") from error
        nodes = list(tree.iter("node"))
        visible_packages = {node.get("package") for node in nodes if geometry(node)}
        allowed = {PACKAGE, None, ""}
        if allow_keyboard:
            allowed.update({"com.google.android.inputmethod.latin", "com.android.inputmethod.latin"})
        require(PACKAGE in visible_packages and visible_packages <= allowed,
                "An unknown app, permission dialog, or foreground hierarchy interrupted QA.")
        return [node for node in nodes if node.get("package") == PACKAGE]

    def visible(self, nodes, label):
        return any(geometry(node) and mentioned(node, label) for node in nodes)

    def wait(self, label):
        for _ in range(6):
            nodes = self.read()
            if self.visible(nodes, label):
                return nodes
            time.sleep(0.5)
        raise UiStop(f"Expected the source-backed screen/control: {label}.")

    def pick(self, nodes, label, role=None):
        matches = {}
        for node in nodes:
            rect = geometry(node)
            if (rect and mentioned(node, label) and node.get("enabled") == "true"
                    and node.get("clickable") == "true" and (role is None or role(node))):
                matches[rect] = node
        require(len(matches) <= 1, f"Ambiguous enabled BIL control: {label}.")
        return next(iter(matches.values()), None)

    def touch(self, node):
        left, top, right, bottom = geometry(node)
        self.window()
        self.adb("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2))

    def tap(self, label, *, within=None, scroll=False, role=None):
        for _ in range(5 if scroll else 1):
            nodes = self.read()
            require(within is None or self.visible(nodes, within),
                    f"Expected screen before selecting {label}: {within}.")
            target = self.pick(nodes, label, role)
            if target is not None:
                self.touch(target)
                return
            if scroll:
                self.scroll(nodes)
        raise UiStop(f"Expected unambiguous enabled BIL control: {label}.")

    def scroll(self, nodes):
        candidates = set(
            geometry(node) for node in nodes if node.get("scrollable") == "true" and geometry(node)
        )
        # Avoid small horizontal carousels, nested date pickers and unowned surfaces.
        candidates = {r for r in candidates if r[3] - r[1] > 400 and r[2] - r[0] > 220}
        require(len(candidates) == 1, "There is no unique, tall BIL accessibility scroll pane.")
        x0, y0, x1, y1 = candidates.pop()
        x = (x0 + x1) // 2
        height = y1 - y0
        self.window()
        self.adb("shell", "input", "swipe", str(x), str(y0 + height * 4 // 5),
                 str(x), str(y0 + height // 5), "375")

    def step(self, title, action=None, *, next_label="Continue"):
        self.wait(title)
        self.visited.append(title)
        if action:
            action()
        self.tap(next_label, within=title)

    def numeric(self, title, value):
        nodes = self.wait(title)
        editable = [
            node for node in nodes
            if node.get("class") == "android.widget.EditText" and node.get("enabled") == "true"
            and not node.get("text", "").strip() and geometry(node)
        ]
        require(len(editable) == 1, f"Expected one empty synthetic measurement field: {title}.")
        self.touch(editable[0])
        nodes = self.read(allow_keyboard=True)
        require(any(node.get("class") == "android.widget.EditText" and node.get("focused") == "true"
                    for node in nodes), "A synthetic field did not gain focus.")
        self.adb("shell", "input", "text", value)
        if re.search(r"\bmInputShown=true\b", self.adb("shell", "dumpsys", "input_method")):
            self.adb("shell", "input", "keyevent", "KEYCODE_BACK")
        require(any(node.get("class") == "android.widget.EditText" and node.get("text") == value
                    for node in self.wait(title)), "Synthetic measurement was not read back exactly.")

    def facts(self):
        title = "A few facts for your estimate"
        self.tap("Male", within=title)
        self.tap("Choose date of birth", within=title)
        self.wait("Date of birth")
        # BIL itself preselects a date 12 years earlier than the latest eligible DOB.
        self.tap("OK", within="Date of birth")
        require(not self.visible(self.wait(title), "Choose date of birth"),
                "BIL did not apply its selected synthetic adult date.")

    def onboard(self):
        self.step("What would you like to work on?",
                  lambda: self.tap("Maintain weight", within="What would you like to work on?"))
        self.step("What is your baseline activity?",
                  lambda: self.tap("Mostly seated", within="What is your baseline activity?"))
        self.step("A few facts for your estimate", self.facts)
        self.step("Choose your units", lambda: self.wait("Metric"))
        self.step("What is your height?", lambda: self.numeric("What is your height?", "175"))
        self.step("What is your current weight?",
                  lambda: self.numeric("What is your current weight?", "72"))
        self.step("Keep your current weight")
        self.step("Add your waist measurement?", next_label="Skip")
        self.step("Add your neck measurement?", next_label="Skip")
        self.step("Your starting plan")
        self.step("Optional connections", next_label="Skip")
        self.step("Choose whether to use cloud AI", next_label="Skip")
        self.step("Ready to start", lambda: self.tap(REVIEW, within="Ready to start"),
                  next_label="Finish setup")

    @staticmethod
    def toggle(node):
        return node.get("checkable") == "true" and node.get("checked") in ("true", "false")

    def set_preview_off(self):
        self.owned_preflight()
        nodes = self.wait("Continue without an account")
        require(self.visible(nodes, "Sign in") and not self.visible(nodes, "More"),
                "Did not observe the original clean guest entry screen.")
        self.tap("Continue without an account", within="Sign in")
        for _ in range(6):
            nodes = self.read()
            if self.visible(nodes, "What would you like to work on?"):
                self.onboard()
                break
            if self.visible(nodes, "More"):
                break
            time.sleep(0.5)
        else:
            raise UiStop("Guest entry did not reach the documented setup or dashboard branch.")
        self.wait("More")
        self.tap("More")
        self.wait("Sharing & Privacy")
        self.tap("Sharing & Privacy")
        for _ in range(5):
            nodes = self.wait("Sharing & Privacy")
            switch = self.pick(nodes, PREVIEW, self.toggle)
            if switch is not None:
                break
            self.scroll(nodes)
        else:
            raise UiStop("The named preview preference has no unique active, checkable BIL control.")
        require(switch.get("checked") == "true" and self.window(),
                "The existing preview switch must be On with live window protection.")
        self.touch(switch)
        for _ in range(6):
            nodes = self.wait("Sharing & Privacy")
            switch_after = self.pick(nodes, PREVIEW, self.toggle)
            if switch_after is not None and switch_after.get("checked") == "false" and not self.window():
                return
            time.sleep(0.5)
        raise UiStop("Could not read the exact preview switch Off and its visible window state.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--owned-avd", default="test")
    parser.add_argument("--expected-api", dest="api", type=int, choices=(26, 29), required=True)
    parser.add_argument("--expected-source", default=os.environ.get("GITHUB_SHA", ""))
    parser.add_argument("--evidence-dir", required=True, type=Path)
    parser.add_argument("--apk", required=True, type=Path)
    parser.add_argument("--preinstall-packages", required=True, type=Path)
    args = parser.parse_args()
    try:
        require(re.fullmatch(r"[0-9a-f]{40}", args.expected_source), "Invalid exact source SHA.")
        require(os.environ.get("GITHUB_ACTIONS") == "true"
                and os.environ.get("GITHUB_REPOSITORY") == REPO
                and os.environ.get("RUNNER_OS") == "Linux"
                and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted",
                "Only the original repository's hosted disposable emulator is admitted.")
        ui = GuestUi(args)
        ui.set_preview_off()
        record = {
            "status": "READ_BACK_OFF_AFTER_ORDINARY_BIL_PREVIEW_UI",
            "source": args.expected_source,
            "api": args.api,
            "screen_capture_attempted": False,
            "onboarding_screens": ui.visited,
        }
        ui.receipt.parent.mkdir(parents=True, exist_ok=True)
        with ui.receipt.open("x", encoding="utf-8") as stream:
            json.dump(record, stream, indent=2)
            stream.write("\n")
    except (KeyError, OSError, UiStop, subprocess.TimeoutExpired) as error:
        reason = str(error) if isinstance(error, UiStop) else type(error).__name__
        print(f"Guest preview phase stopped: {reason}", file=sys.stderr)
        return 1
    print(json.dumps(record))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
