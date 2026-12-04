#!/usr/bin/env bash
set -euo pipefail

readonly app_id='com.bilhealth.bodyintelligencelog'
readonly api_level="${BIL_ANDROID_EMULATOR_API:-}"
readonly apk='build/app/outputs/flutter-apk/app-debug.apk'
evidence="artifacts/release/android_emulator_smoke/api-${BIL_ANDROID_EMULATOR_API:-unknown}"
stage='initialize'

mkdir -p "$evidence"

capture_failure_evidence() {
  local exit_status=$?
  if (( exit_status != 0 )); then
    printf 'exit_status=%s\nstage=%s\n' "$exit_status" "$stage" \
      > "$evidence/failure.txt" || true
    timeout 15s adb devices -l >> "$evidence/failure.txt" 2>&1 || true
    # Same bounded capture as the prelaunch guard; an existing receipt prevents
    # duplicate ADB requests. Diagnostic failure never replaces the original exit.
    timeout 45s python3 tool/release/verify_android_startup_frame.py \
      --capture-failure-diagnostics "$evidence" \
      > "$evidence/failure-diagnostics-command.txt" 2>&1 || true
    timeout 15s adb logcat -d -t 1500 \
      > "$evidence/failure-logcat.txt" 2>&1 || true
    if [[ ! -f "$evidence/startup.png" && ! -f "$evidence/failure-screen.png" ]]; then
      timeout 15s adb exec-out screencap -p \
        > "$evidence/failure-screen.png" 2>&1 || true
    fi
    timeout 15s adb shell dumpsys activity activities \
      > "$evidence/failure-activity-state.txt" 2>&1 || true
    timeout 15s adb shell dumpsys window \
      > "$evidence/failure-window-state.txt" 2>&1 || true
    # Focus can change from Launcher to its ANR dialog after the last poll.
    # Preserve the failed attempt and identify the actual dialog owner.
    timeout 15s python3 tool/release/verify_android_startup_frame.py \
      --window-health-only --require-app-focus \
      --window-state "$evidence/failure-window-state.txt" \
      > "$evidence/failure-window-check.txt" \
      2> "$evidence/failure-window-errors.txt" || true
    if [[ -f "$evidence/failure-diagnostic-last-anr.txt" ]]; then
      cp "$evidence/failure-diagnostic-last-anr.txt" "$evidence/failure-last-anr.txt" || true
    else
      timeout 15s adb shell dumpsys activity lastanr \
        > "$evidence/failure-last-anr.txt" 2>&1 || true
    fi
    timeout 15s adb logcat -b crash -d -t 1000 \
      > "$evidence/failure-crash-logcat.txt" 2>&1 || true
    timeout 15s adb shell uiautomator dump /sdcard/bil-failure-window.xml \
      > "$evidence/failure-uiautomator.txt" 2>&1 || true
    timeout 15s adb pull /sdcard/bil-failure-window.xml "$evidence/failure-window.xml" \
      >/dev/null 2>&1 || true
  fi
  return "$exit_status"
}
trap capture_failure_evidence EXIT

if [[ ! "$api_level" =~ ^(26|29|33|34|35|36)$ ]]; then
  echo 'BIL_ANDROID_EMULATOR_API must be one of 26, 29, 33, 34, 35, or 36.' >&2
  exit 2
fi

stage='verify-debug-apk'
test -s "$apk"
stage='wait-for-emulator-transport'
adb wait-for-device
device_ready=false
for attempt in {1..60}; do
  device_state=$(adb get-state 2>/dev/null || true)
  boot_completed=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
  if [[ "$device_state" == 'device' && "$boot_completed" == '1' ]]; then
    device_ready=true
    break
  fi
  sleep 2
done
if [[ "$device_ready" != true ]]; then
  stage='emulator-boot-timeout'
  echo 'Android emulator did not remain online after boot.' >&2
  exit 3
fi

stage='validate-emulator-api-level'
actual_api_level=$(adb shell getprop ro.build.version.sdk | tr -d '\r')
if [[ "$actual_api_level" != "$api_level" ]]; then
  printf 'Expected API %s but emulator reported API %s.\n' \
    "$api_level" "$actual_api_level" >&2
  exit 4
fi

network_mode='radio-state-not-forced'
stage='capture-launch-scope'
printf '%s\n' "$actual_api_level" > "$evidence/api-level.txt"
printf '%s\n' \
  "source_sha=${GITHUB_SHA:-unknown}" \
  'build_number=33' \
  "network=$network_mode;app_services_disabled=true" \
  "apk_sha256=$(sha256sum "$apk" | awk '{print $1}')" \
  'supabase=false payments=false ads=false community=false push=false' \
  > "$evidence/test-scope.txt"

stage='verify-emulator-system-ui-before-launch'
python3 tool/release/verify_android_startup_frame.py \
  --verify-emulator-before-launch "$evidence"

stage='verify-emulator-display-budget'
python3 tool/release/configure_android_emulator_display.py verify-runtime \
  --api-level "$api_level" --evidence-dir "$evidence"

stage='verify-emulator-memory-budget'
python3 tool/release/configure_android_emulator_memory.py verify-runtime \
  --api-level "$api_level" --evidence-dir "$evidence"

# The owned action creates a fresh, snapshot-disabled AVD. Fail closed if the
# package is already present; never clear a running app immediately before launch.
stage='verify-fresh-app-install'
if ! adb shell pm list packages --user 0 "$app_id" \
    > "$evidence/preinstall-packages.txt" \
    2> "$evidence/preinstall-packages-errors.txt"; then
  echo 'Could not verify that BIL is absent before the fresh install.' >&2
  exit 5
fi
if [[ -n "$(tr -d '[:space:]' < "$evidence/preinstall-packages.txt")" ]]; then
  echo 'BIL or a matching package already exists; a fresh install is required.' >&2
  exit 5
fi
stage='install-debug-apk'
adb install "$apk"
stage='launch-main-activity'
adb shell am start -n "$app_id/.MainActivity"

verify_running_activity() {
  stage='wait-for-app-foreground'
  app_pid=''
  foreground_ready=false
  for attempt in {1..15}; do
    app_pid=$(adb shell pidof "$app_id" | tr -d '\r' || true)
    adb shell dumpsys window > "$evidence/foreground-focused-window.txt"
    window_exit=0
    python3 tool/release/verify_android_startup_frame.py \
      --window-health-only --require-app-focus \
      --window-state "$evidence/foreground-focused-window.txt" \
      > "$evidence/foreground-window-check.txt" \
      2> "$evidence/foreground-window-errors.txt" || window_exit=$?
    if (( window_exit >= 20 && window_exit <= 22 )); then
      cat "$evidence/foreground-window-check.txt" >&2
      cat "$evidence/foreground-window-errors.txt" >&2
      exit "$window_exit"
    fi
    if [[ -n "$app_pid" && "$window_exit" == 0 ]]; then
      foreground_ready=true
      break
    fi
    sleep 2
  done
  if [[ "$foreground_ready" != true ]]; then
    cat "$evidence/foreground-window-check.txt" >&2 || true
    echo 'BIL did not become the actual focused Android window.' >&2
    exit 1
  fi

  stage='wait-for-accessible-app-content-and-first-frame'
  frame_ready=false
  app_content_ready=false
  frame_attempt=0
  for attempt in {1..30}; do
    frame_attempt=$attempt
    if adb shell uiautomator dump /sdcard/bil-startup-window.xml \
        > "$evidence/startup-uiautomator-poll.txt" 2>&1 \
        && adb pull /sdcard/bil-startup-window.xml \
          "$evidence/startup-window.xml" >/dev/null 2>&1; then
      if adb exec-out screencap -p > "$evidence/startup.png" \
          2> "$evidence/screencap-errors.txt"; then
        adb shell dumpsys window > "$evidence/startup-focused-window.txt"
        frame_exit=0
        python3 tool/release/verify_android_startup_frame.py \
            "$evidence/startup.png" "$evidence/startup-window.xml" \
            --window-state "$evidence/startup-focused-window.txt" \
            > "$evidence/startup-frame.txt" \
            2> "$evidence/startup-frame-errors.txt" || frame_exit=$?
        if (( frame_exit >= 20 && frame_exit <= 22 )); then
          cat "$evidence/startup-frame.txt" >&2
          cat "$evidence/startup-frame-errors.txt" >&2
          exit "$frame_exit"
        fi
        if (( frame_exit == 0 )); then
          app_content_ready=true
          frame_ready=true
          break
        fi
      fi
    fi
    sleep 2
  done
  printf 'attempts=%s\napp_content_ready=%s\nframe_ready=%s\n' \
    "$frame_attempt" "$app_content_ready" "$frame_ready" \
    > "$evidence/startup-frame-wait.txt"
  if [[ -f "$evidence/startup.png" ]]; then
    sha256sum "$evidence/startup.png" > "$evidence/startup.sha256"
  fi
  if [[ "$frame_ready" != true ]]; then
    cat "$evidence/startup-frame.txt" >&2 || true
    echo 'BIL did not expose interactive app content and a visible frame within the startup wait.' >&2
    exit 1
  fi

  stage='capture-launch-evidence'
  adb logcat -v threadtime -d -t 5000 > "$evidence/startup-logcat.txt" 2>&1 || true
  adb shell dumpsys activity activities > "$evidence/activity-state.txt" 2>&1 || true
  adb shell dumpsys window windows > "$evidence/window-state.txt" 2>&1 || true
  adb shell uiautomator dump /sdcard/bil-startup-window.xml \
    > "$evidence/uiautomator.txt" 2>&1 || true
  adb pull /sdcard/bil-startup-window.xml "$evidence/startup-window.xml" \
    >/dev/null 2>&1 || true

  stage='verify-first-frame-content'
  if ! python3 tool/release/classify_android_startup_anr.py \
    --logcat "$evidence/startup-logcat.txt" \
    --ui "$evidence/startup-window.xml" \
    --evidence "$evidence/startup-anr-classification.json" \
    > "$evidence/startup-anr-check.txt"; then
    echo 'Android startup ANR evidence check failed.' >&2
    exit 1
  fi

  stage='check-app-crash-log'
  if adb logcat -d -t 2000 --pid="$app_pid" | grep -Eq 'FATAL EXCEPTION|Fatal signal [0-9]+'; then
    echo 'Android reported a fatal app crash during offline startup.' >&2
    exit 1
  fi
}

verify_protected_legacy_startup() {
  stage='verify-protected-default-startup-before-choosing-pixel-evidence'
  local privacy="$evidence/protected-default"
  local serial observed_api marker proved=false
  mkdir -p "$privacy"
  [[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_RUN_ID:-}" =~ ^[0-9]+$ ]]
  serial=$(timeout 10s adb get-serialno | tr -d '\r')
  [[ "$serial" =~ ^emulator-[0-9]+$ ]]
  [[ "$(timeout 10s adb -s "$serial" shell getprop ro.kernel.qemu | tr -d '\r')" == 1 ]]
  observed_api=$(timeout 10s adb -s "$serial" shell getprop ro.build.version.sdk | tr -d '\r')
  [[ "$observed_api" == "$api_level" ]]
  [[ "$(timeout 10s adb -s "$serial" shell getprop ro.product.cpu.abi | tr -d '\r')" == x86_64 ]]
  for trial in {1..12}; do
    marker="bil_${GITHUB_RUN_ID}_${GITHUB_RUN_ATTEMPT:-1}_${api_level}_${trial}"
    if timeout 12s adb -s "$serial" shell uiautomator dump /sdcard/bil-startup-window.xml \
        > "$privacy/uiautomator.txt" 2>&1 \
        && timeout 10s adb -s "$serial" pull /sdcard/bil-startup-window.xml \
          "$privacy/accessibility.xml" >/dev/null 2>&1 \
        && timeout 10s adb -s "$serial" shell dumpsys window -a > "$privacy/window.txt"; then
      timeout 10s adb -s "$serial" shell log -p i -t BILStartupProof "$marker-begin"
      # Android may return an empty capture or an unusable blank viewport for FLAG_SECURE.
      timeout 15s adb -s "$serial" exec-out screencap -p > "$privacy/capture.raw" \
        2> "$privacy/capture-errors.txt" || true
      timeout 10s adb -s "$serial" shell log -p i -t BILStartupProof "$marker-end"
      timeout 10s adb -s "$serial" logcat -v threadtime -d -s \
        BILStartupProof:I SurfaceFlinger:W AndroidRuntime:E ActivityManager:E > "$privacy/capture-events.txt"
      if python3 tool/release/verify_android_protected_startup.py \
          --api "$api_level" --window-state "$privacy/window.txt" \
          --accessibility-tree "$privacy/accessibility.xml" --capture "$privacy/capture.raw" \
          --events "$privacy/capture-events.txt" --marker "$marker" \
          > "$privacy/result.partial.json" 2> "$privacy/verification-error.txt"; then
        mv -- "$privacy/result.partial.json" "$privacy/result.json"
        proved=true
        break
      fi
    fi
    sleep 2
  done
  if [[ "$proved" != true ]]; then
    cat "$privacy/verification-error.txt" >&2 || true
    echo 'Protected default startup was not proved. The app preference was not changed.' >&2
    exit 1
  fi

  stage='choose-app-preview-preference-on-owned-disposable-guest'
  python3 tool/release/select_android_qa_preview_preference.py \
    --serial "$serial" --expected-api "$api_level" \
    --evidence-dir "$privacy/preview-choice" --apk "$apk" \
    --preinstall-packages "$evidence/preinstall-packages.txt"

  stage='relaunch-same-guest-for-original-pixel-validation'
  timeout 15s adb -s "$serial" shell am force-stop "$app_id"
  timeout 20s adb -s "$serial" shell am start -n "$app_id/.MainActivity"
  printf '%s\n' 'default_startup=protected-default/result.json' \
    'startup.png=separate_relaunch_after_explicit_local_preview_preference' \
    'default_startup_pixels_verified=false' > "$evidence/startup-phase-scope.txt"
}

if [[ "$api_level" == 26 || "$api_level" == 29 ]]; then
  verify_protected_legacy_startup
fi

verify_running_activity

if [[ "$api_level" == 26 ]]; then
  stage='qualify-early-flutter-window-relaunch'
  evidence="$evidence/early-relaunch"
  mkdir -p "$evidence"
  nonce=$(python3 -c 'import secrets; print(secrets.token_hex(16))')
  printf '%s\n' "$nonce" > "$evidence/nonce.txt"
  timeout 270s adb shell am instrument -w -r -e nonce "$nonce" \
    "$app_id/.Api26FirstDrawInstrumentation" > "$evidence/instrumentation.txt" 2>&1 &
  instrumentation_pid=$!
  ready=false
  for attempt in {1..80}; do
    if adb shell run-as "$app_id" ls "cache/bil-drew-$nonce" >/dev/null 2>&1; then
      ready=true
      break
    fi
    kill -0 "$instrumentation_pid" 2>/dev/null || break
    sleep 1
  done
  if [[ "$ready" != true ]]; then
    cat "$evidence/instrumentation.txt" >&2
    echo 'No qualified API 26 early relaunch and replacement draw.' >&2
    exit 1
  fi
  verify_running_activity
  stage='verify-early-relaunch-result'
  adb shell run-as "$app_id" touch "cache/bil-captured-$nonce"
  wait "$instrumentation_pid"
  tr -d '\r' < "$evidence/instrumentation.txt" > "$evidence/result.txt"
  grep -Fxq "INSTRUMENTATION_RESULT: verified=$nonce" "$evidence/result.txt"
  grep -Fxq "INSTRUMENTATION_RESULT: pid=$app_pid" "$evidence/result.txt"
  grep -Fxq 'INSTRUMENTATION_CODE: -1' "$evidence/result.txt"
fi
