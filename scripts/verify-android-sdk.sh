#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/.." && pwd)"
sdk_paths=()
sdk_sources=()

if [[ -n "${ANDROID_SDK_ROOT:-}" ]]; then
  sdk_paths+=("$ANDROID_SDK_ROOT")
  sdk_sources+=(ANDROID_SDK_ROOT)
fi
if [[ -n "${ANDROID_HOME:-}" ]]; then
  sdk_paths+=("$ANDROID_HOME")
  sdk_sources+=(ANDROID_HOME)
fi

cd "$repo_root"
local_properties="$repo_root/local.properties"
if [[ -f "$local_properties" ]]; then
  local_sdk="$(awk -F= '
    /^[[:space:]]*[#!]/ { next }
    {
      key = $1
      gsub(/[[:space:]]/, "", key)
      if (key == "sdk.dir") {
        sub(/^[^=]*=/, "", $0)
        sub(/^[[:space:]]*/, "", $0)
        gsub(/\\ /, " ", $0)
        value = $0
      }
    }
    END { if (value != "") print value }
  ' "$local_properties")"
  if [[ -n "$local_sdk" ]]; then
    if [[ "$local_sdk" != /* ]]; then
      local_sdk="$repo_root/$local_sdk"
    fi
    sdk_paths+=("$local_sdk")
    sdk_sources+=("local.properties sdk.dir")
  fi
fi

if [[ "${#sdk_paths[@]}" -eq 0 ]]; then
  printf 'Set ANDROID_SDK_ROOT or ANDROID_HOME, or configure local.properties sdk.dir.\n' >&2
  exit 1
fi

sdk_root=''
sdk_source=''
for index in "${!sdk_paths[@]}"; do
  selected_path="${sdk_paths[$index]}"
  normalized_path="$(realpath -e -- "$selected_path" 2>/dev/null || true)"
  if [[ -z "$normalized_path" ]]; then
    printf 'Configured Android SDK path from %s does not exist: %s\n' "${sdk_sources[$index]}" "$selected_path" >&2
    exit 1
  fi
  if [[ -z "$sdk_root" ]]; then
    sdk_root="$normalized_path"
    sdk_source="${sdk_sources[$index]}"
  elif [[ "$sdk_root" != "$normalized_path" ]]; then
    printf 'Conflicting Android SDK selections: %s resolves to %s, while %s resolves to %s.\n' \
      "$sdk_source" "$sdk_root" "${sdk_sources[$index]}" "$normalized_path" >&2
    exit 1
  fi
done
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
