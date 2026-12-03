#!/usr/bin/env bash
set -euo pipefail

# Regression for the independent review finding: the preflight must not replay a stale ACL mask.
if [[ "$(id -u)" -eq 0 ]]; then
  printf 'Run this fixture as an unprivileged user so file access reflects the ACL model.\n' >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
temp_root="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
fixture="$(mktemp -d "$temp_root/android-kvm-mask-race.XXXXXX")"
trap 'rm -rf -- "$fixture"' EXIT

bin="$fixture/bin"
sdk="$fixture/sdk"
node="$fixture/kvm-device"
helper="$fixture/prepare-emulator-kvm.sh"
acl_state="$fixture/acl-state"
call_log="$fixture/setfacl-call"
accel_log="$fixture/acceleration-call"
mkdir -p "$bin" "$sdk/emulator"
touch "$node"
chmod 000 "$node"
printf 'mask=rw-\nuser=none\n' > "$acl_state"
printf '#!/usr/bin/env bash\nprintf "KVM acceleration is installed and usable\\n" > "$ACCEL_LOG"\nprintf "KVM acceleration is installed and usable\\n"\n' > "$sdk/emulator/emulator"
chmod +x "$sdk/emulator/emulator"

python3 - "$root/scripts/prepare-emulator-kvm.sh" "$helper" "$node" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text()
if source.count("node=/dev/kvm") != 1:
    raise SystemExit("Expected one KVM device declaration")
source = source.replace("node=/dev/kvm", f'node="{sys.argv[3]}"', 1)
if source.count('if [[ ! -c "$node" ]]; then') != 1:
    raise SystemExit("Expected one character-device guard")
source = source.replace('if [[ ! -c "$node" ]]; then', 'if [[ ! -e "$node" ]]; then', 1)
Path(sys.argv[2]).write_text(source)
PY
chmod +x "$helper"

cat > "$bin/getfacl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mask="$(sed -n 's/^mask=//p' "$ACL_STATE")"
user="$(sed -n 's/^user=//p' "$ACL_STATE")"
if [[ "$mask" == none ]]; then
  mask=''
fi
printf '# file: %s\n' "$KVM_NODE"
printf 'user::rw-\ngroup::rw-\n'
if [[ "$user" != none ]]; then
  printf 'user:%s:%s\n' "$EFFECTIVE_UID" "$user"
fi
if [[ -n "$mask" ]]; then
  printf 'mask::%s\n' "$mask"
fi
printf 'other::---\n'
EOF

cat > "$bin/setfacl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" > "$CALL_LOG"
if [[ "$1" != --no-mask ]]; then
  printf 'Expected setfacl --no-mask.\n' >&2
  exit 2
fi
mask="$(sed -n 's/^mask=//p' "$ACL_STATE")"
user="$(sed -n 's/^user=//p' "$ACL_STATE")"
if [[ "$mask" == none ]]; then
  mask=''
fi

# Model another runner process narrowing the live mask after the helper's ACL read.
if [[ "${SIMULATE_MASK_NARROWING:-yes}" == yes ]]; then
  mask='r--'
elif [[ -z "$mask" ]]; then
  mask='rw-'
fi
changes=''
next_is_changes=no
for argument in "$@"; do
  if [[ "$next_is_changes" == yes ]]; then
    changes="$argument"
    break
  fi
  if [[ "$argument" == -m ]]; then
    next_is_changes=yes
  fi
done
if [[ -z "$changes" ]]; then
  printf 'No ACL modification was supplied.\n' >&2
  exit 2
fi
remaining="$changes"
while [[ -n "$remaining" ]]; do
  change="${remaining%%,*}"
  if [[ "$remaining" == *,* ]]; then
    remaining="${remaining#*,}"
  else
    remaining=''
  fi
  case "$change" in
    "u:$EFFECTIVE_UID:"*) user="${change##*:}" ;;
    m::*) mask="${change#*::}" ;;
  esac
done
if [[ "$user" == rw ]]; then
  user='rw-'
fi
printf 'mask=%s\nuser=%s\n' "$mask" "$user" > "$ACL_STATE"
if [[ "$user" == *r* && "$mask" == *r* ]]; then
  if [[ "$user" == *w* && "$mask" == *w* ]]; then
    chmod 600 "$KVM_NODE"
  else
    chmod 400 "$KVM_NODE"
  fi
else
  chmod 000 "$KVM_NODE"
fi
EOF

cat > "$bin/sudo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
exec "$@"
EOF

cat > "$bin/stat" <<'EOF'
#!/usr/bin/env bash
printf 'KVM device: type=character special file mode=660 owner=0 group=993\n'
EOF

chmod +x "$bin/getfacl" "$bin/setfacl" "$bin/sudo" "$bin/stat"
status=0
PATH="$bin:$PATH" \
ACL_STATE="$acl_state" \
CALL_LOG="$call_log" \
ACCEL_LOG="$accel_log" \
KVM_NODE="$node" \
EFFECTIVE_UID="$(id -u)" \
ANDROID_SDK_ROOT="$sdk" \
"$helper" > "$fixture/preflight.log" 2>&1 || status=$?

if [[ "$status" -eq 0 ]]; then
  cat "$fixture/preflight.log" >&2
  printf 'The preflight accepted and overwrote a mask narrowed after its ACL read.\n' >&2
  exit 1
fi
if ! grep -Fq 'KVM ACL mask changed unexpectedly' "$fixture/preflight.log"; then
  cat "$fixture/preflight.log" >&2
  printf 'The preflight failed for a reason other than the narrowed live mask.\n' >&2
  exit 1
fi
if grep -Fq 'm::' "$call_log"; then
  printf 'The ACL write included a mask update: %s\n' "$(cat "$call_log")" >&2
  exit 1
fi
if ! grep -Fxq 'mask=r--' "$acl_state" || ! grep -Fxq 'user=rw-' "$acl_state"; then
  printf 'The UID-only write did not leave the narrowed mask in place.\n' >&2
  cat "$acl_state" >&2
  exit 1
fi
if [[ -e "$accel_log" ]]; then
  printf 'The preflight proceeded to the acceleration check after access was narrowed.\n' >&2
  exit 1
fi

printf 'The KVM preflight left the concurrent r-- mask unchanged and stopped before acceleration.\n'

# Preserve the README's no-mask path: the owning-group permissions remain the limit.
chmod 000 "$node"
printf 'mask=none\nuser=none\n' > "$acl_state"
rm -f "$call_log" "$accel_log"
status=0
PATH="$bin:$PATH" \
ACL_STATE="$acl_state" \
CALL_LOG="$call_log" \
ACCEL_LOG="$accel_log" \
KVM_NODE="$node" \
EFFECTIVE_UID="$(id -u)" \
SIMULATE_MASK_NARROWING=no \
ANDROID_SDK_ROOT="$sdk" \
"$helper" > "$fixture/no-mask.log" 2>&1 || status=$?
if [[ "$status" -ne 0 ]]; then
  cat "$fixture/no-mask.log" >&2
  printf 'The preflight failed to grant access when no mask existed and owning-group permissions were sufficient.\n' >&2
  exit 1
fi
if ! grep -Fxq 'mask=rw-' "$acl_state" || ! grep -Fxq 'user=rw-' "$acl_state"; then
  printf 'The no-mask grant did not retain the owning-group permissions.\n' >&2
  cat "$acl_state" >&2
  exit 1
fi
if ! grep -Fq 'u:'"$(id -u)"':rw' "$call_log" || grep -Fq 'm::' "$call_log"; then
  printf 'The no-mask grant did not update only the named user ACL entry.\n' >&2
  cat "$call_log" >&2
  exit 1
fi
if [[ ! -e "$accel_log" ]]; then
  printf 'The preflight did not continue after the safe no-mask grant.\n' >&2
  cat "$fixture/no-mask.log" >&2
  exit 1
fi
printf 'The KVM preflight granted the current user using unchanged owning-group permissions when no mask existed.\n'
