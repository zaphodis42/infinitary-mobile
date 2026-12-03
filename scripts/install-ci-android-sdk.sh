#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/.." && pwd)"
source "$script_dir/android-sdk-selection.sh"
sdk_root="$(resolve_android_sdk_root "$repo_root")"
export ANDROID_HOME="$sdk_root"
export ANDROID_SDK_ROOT="$sdk_root"

if [[ ! -s "$sdk_root/licenses/android-sdk-license" ]]; then
  printf 'The Android SDK license must already be accepted; this installer does not accept it.\n' >&2
  exit 1
fi

bootstrap_sdkmanager=''
for candidate in \
  "$sdk_root/cmdline-tools/19.0/bin/sdkmanager" \
  "$sdk_root/cmdline-tools/latest/bin/sdkmanager" \
  "$sdk_root"/cmdline-tools/*/bin/sdkmanager \
  "$sdk_root/tools/bin/sdkmanager"; do
  if [[ -x "$candidate" ]]; then
    bootstrap_sdkmanager="$candidate"
    break
  fi
done
if [[ -z "$bootstrap_sdkmanager" ]]; then
  bootstrap_sdkmanager="$(command -v sdkmanager || true)"
fi
if [[ -z "$bootstrap_sdkmanager" ]]; then
  printf 'sdkmanager is required to install pinned Android SDK packages (not found in the selected SDK root or PATH).\n' >&2
  exit 1
fi

"$bootstrap_sdkmanager" --sdk_root="$sdk_root" --install 'cmdline-tools;19.0'
sdkmanager="$sdk_root/cmdline-tools/19.0/bin/sdkmanager"
if [[ ! -x "$sdkmanager" ]]; then
  printf 'The pinned command-line tools did not install at %s.\n' "$sdkmanager" >&2
  exit 1
fi
"$sdkmanager" --sdk_root="$sdk_root" --install \
  'platforms;android-36' \
  'build-tools;35.0.0' \
  'platform-tools' \
  'emulator' \
  'system-images;android-29;default;x86_64' \
  'system-images;android-36;default;x86_64'

"$script_dir/verify-android-sdk.sh"

if [[ -n "${GITHUB_PATH:-}" ]]; then
  printf '%s\n' "$sdk_root/cmdline-tools/19.0/bin" "$sdk_root/platform-tools" "$sdk_root/emulator" >> "$GITHUB_PATH"
fi
if [[ -n "${GITHUB_ENV:-}" ]]; then
  printf 'ANDROID_HOME=%s\nANDROID_SDK_ROOT=%s\n' "$sdk_root" "$sdk_root" >> "$GITHUB_ENV"
fi
