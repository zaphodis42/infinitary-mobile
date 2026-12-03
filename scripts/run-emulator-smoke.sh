#!/usr/bin/env bash
set -euo pipefail

api="${1:?Pass API 29 or 36}"
case "$api" in
  29|36) ;;
  *) printf 'Supported smoke-test API levels are 29 and 36.\n' >&2; exit 2 ;;
esac

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
source "$root/scripts/android-sdk-selection.sh"
sdk_root="$(resolve_android_sdk_root "$root")"
export ANDROID_HOME="$sdk_root"
export ANDROID_SDK_ROOT="$sdk_root"
if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
  printf 'The CI runner needs readable and writable /dev/kvm for this emulator check.\n' >&2
  id >&2
  readable=no
  writable=no
  if [[ -r /dev/kvm ]]; then readable=yes; fi
  if [[ -w /dev/kvm ]]; then writable=yes; fi
  printf 'KVM access as the current user: read=%s write=%s\n' "$readable" "$writable" >&2
  if [[ -e /dev/kvm || -L /dev/kvm ]]; then
    if ! stat -Lc 'KVM device: type=%F mode=%a owner=%u group=%g' -- /dev/kvm >&2; then
      printf 'Could not read KVM device metadata.\n' >&2
    fi
    if ! getfacl -p -- /dev/kvm >&2; then
      printf 'Could not read the KVM device ACL.\n' >&2
    fi
  else
    printf 'KVM device is absent: /dev/kvm\n' >&2
  fi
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
run_storage="$(mktemp -d "$RUNNER_TEMP/android-smoke-api-$api.XXXXXX")"
export ANDROID_USER_HOME="$run_storage/android-user-home"
export ANDROID_AVD_HOME="$run_storage/avd"
avd_name="infinitary-api-$api"
image="system-images;android-$api;default;x86_64"
emulator_log="$run_storage/emulator.log"
emulator_port=5554
device_serial="emulator-$emulator_port"
emulator_pid=''

export ANDROID_SERIAL="$device_serial"

cleanup() {
  local status=$?
  if [[ "$status" -ne 0 && -f "$emulator_log" ]]; then
    cat "$emulator_log"
  fi
  if [[ -n "$emulator_pid" ]]; then
    kill "$emulator_pid" >/dev/null 2>&1 || true
    wait "$emulator_pid" >/dev/null 2>&1 || true
  fi
  rm -rf -- "$run_storage"
  exit "$status"
}
trap cleanup EXIT

mkdir -p "$ANDROID_USER_HOME" "$ANDROID_AVD_HOME"
existing_devices="$("$adb" devices | awk '
  /^List of devices attached$/ { listing = 1; next }
  listing && NF { print }
')"
if [[ -n "$existing_devices" ]]; then
  printf 'Refusing to start an emulator while pre-existing ADB targets are visible:\n%s\n' "$existing_devices" >&2
  exit 1
fi

printf 'no\n' | "$avdmanager" create avd \
  --name "$avd_name" --package "$image" --device pixel_2 --sdcard 512M
"$emulator" -avd "$avd_name" -no-window -no-audio -no-boot-anim \
  -no-snapshot -wipe-data -gpu swiftshader_indirect -accel on -port "$emulator_port" \
  > "$emulator_log" 2>&1 &
emulator_pid=$!

timeout 180 "$adb" -s "$device_serial" wait-for-device
if ! kill -0 "$emulator_pid" 2>/dev/null; then
  printf 'The API %s emulator process exited before its device became available.\n' "$api" >&2
  exit 1
fi
deadline=$((SECONDS + 180))
while [[ "$("$adb" -s "$device_serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)" != '1' ]]; do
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
actual_api="$("$adb" -s "$device_serial" shell getprop ro.build.version.sdk | tr -d '\r')"
if [[ "$actual_api" != "$api" ]]; then
  printf 'Emulator API mismatch: expected %s, found %s.\n' "$api" "$actual_api" >&2
  exit 1
fi
printf 'Booted stock Android API %s emulator.\n' "$actual_api"

if [[ "$api" == '29' ]]; then
  "$root/scripts/check-smoke-test-mutation.sh" "$api" "$device_serial"
fi
for pass in 1 2 3; do
  printf 'Instrumented smoke pass %s of 3 on API %s.\n' "$pass" "$api"
  ./gradlew --no-daemon --console=plain \
    "-Pandroid.injected.device.serial=$device_serial" :app:connectedDebugAndroidTest --rerun
done
