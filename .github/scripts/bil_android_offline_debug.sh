#!/usr/bin/env bash
set -euo pipefail

if (( $# == 0 )); then
  echo 'Expected an isolated Android QA command' >&2
  exit 2
fi

android_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../android" && pwd -P)"
existing_config="$(find "$android_root/app" -name google-services.json -print -quit)"
if [[ -n "$existing_config" ]]; then
  echo 'Offline Android QA requires a source checkout without Firebase configuration' >&2
  exit 2
fi

init_dir="${GRADLE_USER_HOME:-$HOME/.gradle}/init.d"
mkdir -p -- "$init_dir"
init_script="$(mktemp "$init_dir/bil-offline-android-debug.XXXXXXXX.gradle")"
trap 'rm -f -- "$init_script"' EXIT
cat > "$init_script" <<'GRADLE'
gradle.projectsEvaluated { build ->
    def androidRoot = System.getenv('BIL_OFFLINE_ANDROID_QA_ROOT')
    if (androidRoot == null || build.rootProject.rootDir.canonicalFile != new File(androidRoot).canonicalFile) {
        return
    }
    // Keep the plugin task active and use its unconfigured debug behavior.
    build.rootProject.project(':app').tasks.named('processDebugGoogleServices').configure { task ->
        def strategy = task.missingGoogleServicesStrategy
        strategy.set(Enum.valueOf(strategy.get().declaringClass, 'IGNORE'))
    }
}
GRADLE

BIL_OFFLINE_ANDROID_QA_ROOT="$android_root" "$@"
