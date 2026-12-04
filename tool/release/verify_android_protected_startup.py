#!/usr/bin/env python3
"""Prove an owned emulator's protected startup without claiming a visible PNG."""

import argparse
import json
import re
from pathlib import Path
from zlib import error as ZlibError

from verify_android_startup_frame import (
    APP_PACKAGE,
    frame_is_blank,
    has_interactive_app_content,
    inspect_frame,
    inspect_window_state,
)

OWNER = re.escape(f"{APP_PACKAGE}/{APP_PACKAGE}.MainActivity")
FOCUSED_APP = re.compile(rf"Window\{{([0-9a-f]+) u0 {OWNER}\}}", re.IGNORECASE)
WINDOW_HEADING = re.compile(r"^[ \t]*Window #\d+ Window\{[^\r\n]+\}:[ \t]*$", re.MULTILINE)
WINDOWS_SECTION = re.compile(r"^WINDOW MANAGER WINDOWS\b", re.MULTILINE)
CAPTURE_DENIAL = re.compile(r"\bSurfaceFlinger\s*:\s*FB is protected: PERMISSION_DENIED\b")
TRACE_MARKER = re.compile(r"[A-Za-z0-9_-]{12,80}")


def require(condition: bool, reason: str) -> None:
    if not condition:
        raise ValueError(reason)


def focused_window_protection(state: str, api: int) -> tuple[str, bool]:
    """Read the live app window using the output of the actual SDK's WindowManager."""
    history = re.search(r"^WINDOW MANAGER LAST ANR\b", state, re.MULTILINE)
    if history is not None:
        live = re.search(r"^WINDOW MANAGER POLICY STATE\b", state[history.end():], re.MULTILINE)
        require(live is not None, "saved ANR state cannot establish live BIL focus")
        state = state[history.end() + live.start():]
    focuses = re.findall(r"^[ \t]*mCurrentFocus[ \t]*=[ \t]*([^\r\n]*)", state, re.MULTILINE)
    focuses = list(dict.fromkeys(line.strip() for line in focuses))
    match = FOCUSED_APP.fullmatch(focuses[0]) if len(focuses) == 1 else None
    require(match is not None, "focused window is not the BIL MainActivity")
    window_id = match.group(1)
    windows = list(WINDOWS_SECTION.finditer(state))
    require(len(windows) == 1, "exactly one live window detail section is required")
    state = state[windows[0].end():]
    headings = list(WINDOW_HEADING.finditer(state))
    candidates = [
        state[heading.end():headings[index + 1].start() if index + 1 < len(headings) else len(state)]
        for index, heading in enumerate(headings)
        if f"Window{{{window_id} u0 {APP_PACKAGE}/{APP_PACKAGE}.MainActivity}}:" in heading.group()
    ]
    require(len(candidates) == 1, "focused app window has no unambiguous details")
    block = candidates[0]
    required = (
        r"\bmHasSurface=true\b",
        r"\bisReadyForDisplay\(\)=true\b",
        r"^[ \t]*Surface: shown=true\b",
    )
    if api == 26:
        # Android 8 exposes visibility and draw state in the full window dump.
        required += (r"\bmViewVisibility=0x0\b", r"\bmDrawState=HAS_DRAWN\b")
        flags = re.findall(r"^[ \t]*mAttrs=\{[^\r\n]*[ \t]fl=#([0-9a-f]+)\b", block, re.MULTILINE)
        require(len(flags) == 1, "Android 8 window flags are missing or ambiguous")
        secure = bool(int(flags[0], 16) & 0x00002000)
    else:
        required += (r"^[ \t]*isOnScreen=true\b", r"^[ \t]*isVisible=true\b")
        flags = re.findall(r"^[ \t]*fl=([^\r\n]+)$", block, re.MULTILINE)
        require(len(flags) == 1, "Android 10 window flags are missing or ambiguous")
        secure = "SECURE" in flags[0].split()
    require(all(re.search(field, block, re.MULTILINE) for field in required),
            "the focused BIL surface is not shown and ready")
    return window_id, secure


def visible_secure_focus(window_state: Path, api: int = 29) -> str:
    report = inspect_window_state(window_state)
    require(report["window_status"] == "APP_FOCUSED", "BIL does not own live input focus")
    state = window_state.read_text(encoding="utf-8", errors="replace")
    window_id, secure = focused_window_protection(state, api)
    require(secure, "the app's focused window is not secure")
    return window_id


def measured_denial(events: str, marker: str) -> None:
    require(TRACE_MARKER.fullmatch(marker) is not None, "invalid capture marker")
    start = re.compile(rf"\bBILStartupProof\s*:\s*{re.escape(marker)}-begin\s*$")
    end = re.compile(rf"\bBILStartupProof\s*:\s*{re.escape(marker)}-end\s*$")
    lines = events.splitlines()
    before = [number for number, line in enumerate(lines) if start.search(line)]
    after = [number for number, line in enumerate(lines) if end.search(line)]
    require(len(before) == 1 and len(after) == 1 and before[0] < after[0],
            "missing or duplicate capture boundaries")
    attempt = lines[before[0] + 1:after[0]]
    require(any(CAPTURE_DENIAL.search(line) for line in attempt),
            "SurfaceFlinger did not record a protected capture denial in this attempt")
    require(not any("FATAL EXCEPTION" in line or f"ANR in {APP_PACKAGE}" in line for line in attempt),
            "capture included an app crash or ANR")


def require_unusable_capture(path: Path) -> None:
    if path.stat().st_size == 0:
        return
    require(frame_is_blank(inspect_frame(path)),
            "protected capture contains a visible app viewport")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--api", required=True, type=int, choices=(26, 29))
    parser.add_argument("--window-state", required=True, type=Path)
    parser.add_argument("--accessibility-tree", required=True, type=Path)
    parser.add_argument("--capture", required=True, type=Path)
    parser.add_argument("--events", required=True, type=Path)
    parser.add_argument("--marker", required=True)
    args = parser.parse_args()
    try:
        require(has_interactive_app_content(args.accessibility_tree),
                "there is no owned enabled clickable BIL control")
        id_at_focus = visible_secure_focus(args.window_state, args.api)
        measured_denial(args.events.read_text(encoding="utf-8", errors="replace"), args.marker)
        require_unusable_capture(args.capture)
    except (OSError, ValueError, ZlibError) as error:
        parser.exit(1, f"protected-startup verification failed: {error}\n")
    print(json.dumps({
        "schema": "bil.qa.android.protected-default-startup.v1",
        "api_level": args.api,
        "focused_main_activity_window_id": id_at_focus,
        "owned_enabled_clickable_control": True,
        "secure_drawn_surface": True,
        "surfaceflinger_capture_denied": True,
        "default_pixel_frame_verified": False,
    }, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
