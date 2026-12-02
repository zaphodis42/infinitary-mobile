#!/usr/bin/env bash
set -euo pipefail

api="${1:?Pass the emulator API level}"
device_serial="${2:?Pass the owned emulator serial}"
: "${RUNNER_TEMP:?The mutation check needs isolated runner storage}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
source_file='app/src/main/java/com/infinitary/mobile/MainActivity.kt'
original="$(mktemp "$RUNNER_TEMP/MainActivity.XXXXXX")"
log="$RUNNER_TEMP/smoke-mutation-api-$api.log"
cp "$source_file" "$original"
restore_source() {
  cp "$original" "$source_file"
  rm -f "$original"
}
trap restore_source EXIT

python3 - "$source_file" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1])
text = source.read_text()
original = r'text = "Infinitary Mobile\nAndroid project skeleton"'
mutated = r'text = "Infinitary Mobile\nChanged placeholder"'
if text.count(original) != 1:
    raise SystemExit("The expected placeholder statement was not unique")
source.write_text(text.replace(original, mutated, 1))
PY

if ./gradlew --no-daemon --console=plain \
  "-Pandroid.injected.device.serial=$device_serial" :app:connectedDebugAndroidTest --rerun > "$log" 2>&1; then
  cat "$log"
  printf 'The instrumented test accepted a deliberately changed placeholder.\n' >&2
  exit 1
fi
if ! grep -Fq 'The placeholder text should appear' "$log"; then
  cat "$log"
  printf 'The mutation failed for a reason other than the placeholder assertion.\n' >&2
  exit 1
fi
grep -F 'The placeholder text should appear' "$log" | tail -n 1
printf 'The instrumented test rejected the changed placeholder on API %s.\n' "$api"
restore_source
trap - EXIT
