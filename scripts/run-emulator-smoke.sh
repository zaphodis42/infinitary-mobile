#!/usr/bin/env bash
set -euo pipefail

api="${1:?Pass API 29 or 36}"
case "$api" in
  29|36) ;;
  *) printf 'Supported smoke-test API levels are 29 and 36.\n' >&2; exit 2 ;;
esac

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
sdk_root="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
if [[ -z "$sdk_root" ]]; then
  printf 'Set ANDROID_SDK_ROOT or ANDROID_HOME to the Android SDK directory.\n' >&2
  exit 1
fi
if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
  printf 'The CI runner needs readable and writable /dev/kvm for this emulator check.\n' >&2
  exit 1
fi

avdmanager="$sdk_root/cmdline-tools/19.0/bin/avdmanager"
emulator="$sdk_root/emulator/emulator"
adb="$sdk_root/platform-tools/adb"
for executable in "$avdmanager" "$emulator" "$adb"; do
  if [[ ! -x "$executable" ]]; then
    printf 'Missing pinned Android SDK executable: %s\n' "$executable" >&2
    exit 1
  fi
done

: "${RUNNER_TEMP:?The emulator needs isolated runner storage}"
export ANDROID_USER_HOME="${ANDROID_USER_HOME:-$RUNNER_TEMP/android-user-home}"
export ANDROID_AVD_HOME="${ANDROID_AVD_HOME:-$ANDROID_USER_HOME/avd}"
mkdir -p "$ANDROID_USER_HOME" "$ANDROID_AVD_HOME"
avd_name="infinitary-api-$api"
image="system-images;android-$api;default;x86_64"
emulator_log="$RUNNER_TEMP/emulator-api-$api.log"
emulator_pid=''

cleanup() {
  local status=$?
  if [[ "$status" -ne 0 && -f "$emulator_log" ]]; then
    cat "$emulator_log"
  fi
  if [[ -n "$emulator_pid" ]]; then
    "$adb" -s emulator-5554 emu kill >/dev/null 2>&1 || true
    kill "$emulator_pid" >/dev/null 2>&1 || true
    wait "$emulator_pid" >/dev/null 2>&1 || true
  fi
  "$avdmanager" --sdk_root="$sdk_root" delete avd --name "$avd_name" >/dev/null 2>&1 || true
  exit "$status"
}
trap cleanup EXIT

printf 'no\n' | "$avdmanager" --sdk_root="$sdk_root" create avd \
  --force --name "$avd_name" --package "$image" --device pixel_2 --sdcard 512M
"$emulator" -avd "$avd_name" -no-window -no-audio -no-boot-anim \
  -no-snapshot -wipe-data -gpu swiftshader_indirect -accel on -port 5554 \
  > "$emulator_log" 2>&1 &
emulator_pid=$!

timeout 180 "$adb" -s emulator-5554 wait-for-device
deadline=$((SECONDS + 180))
while [[ "$("$adb" -s emulator-5554 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)" != '1' ]]; do
  if (( SECONDS >= deadline )); then
    printf 'The API %s emulator did not finish booting within 180 seconds.\n' "$api" >&2
    exit 1
  fi
  if ! kill -0 "$emulator_pid" 2>/dev/null; then
    printf 'The API %s emulator process exited before boot completed.\n' "$api" >&2
    exit 1
  fi
  sleep 1
done
actual_api="$("$adb" -s emulator-5554 shell getprop ro.build.version.sdk | tr -d '\r')"
if [[ "$actual_api" != "$api" ]]; then
  printf 'Emulator API mismatch: expected %s, found %s.\n' "$api" "$actual_api" >&2
  exit 1
fi
printf 'Booted stock Android API %s emulator.\n' "$actual_api"

if [[ "$api" == '29' ]]; then
  "$root/scripts/check-smoke-test-mutation.sh" "$api"
fi
for pass in 1 2 3; do
  printf 'Instrumented smoke pass %s of 3 on API %s.\n' "$pass" "$api"
  ./gradlew --offline --no-daemon --console=plain --rerun-tasks \
    :app:connectedDebugAndroidTest
done
