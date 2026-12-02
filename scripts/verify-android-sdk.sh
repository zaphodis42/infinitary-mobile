#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/.." && pwd)"
source "$script_dir/android-sdk-selection.sh"
sdk_root="$(resolve_android_sdk_root "$repo_root")"
export ANDROID_HOME="$sdk_root"
export ANDROID_SDK_ROOT="$sdk_root"
printf 'Android SDK path selected by Gradle: %s\n' "$sdk_root"

check_revision() {
  local package_path="$1"
  local expected="$2"
  local properties="$sdk_root/$package_path/source.properties"
  if [[ ! -f "$properties" ]]; then
    printf 'Missing Android SDK package: %s\n' "$package_path" >&2
    return 1
  fi
  local actual
  actual="$(awk -F= '$1 == "Pkg.Revision" { gsub(/[[:space:]]/, "", $2); print $2; exit }' "$properties")"
  if [[ "$actual" != "$expected" ]]; then
    printf 'Android SDK package %s revision mismatch: expected %s, found %s\n' "$package_path" "$expected" "${actual:-missing}" >&2
    return 1
  fi
  printf '%s revision %s verified\n' "$package_path" "$actual"
}

check_revision 'platforms/android-36' '2'
check_revision 'build-tools/35.0.0' '35.0.0'
check_revision 'platform-tools' '37.0.3'
check_revision 'cmdline-tools/19.0' '19.0'
check_revision 'emulator' '37.3.10'
check_revision 'system-images/android-29/default/x86_64' '8'
check_revision 'system-images/android-36/default/x86_64' '2'
