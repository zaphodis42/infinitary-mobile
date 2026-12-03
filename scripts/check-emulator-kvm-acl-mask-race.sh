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

assert_uid_only_acl_write_history() {
  local scenario="$1"
  python3 - "$call_log" "$(id -u)" "$node" "$scenario" <<'PY'
from pathlib import Path
import sys

log_path, uid, node, scenario = sys.argv[1:]
records = [record for record in Path(log_path).read_bytes().split(b"\0\0") if record]
if not records:
    raise SystemExit(f"{scenario}: no ACL writes were recorded")
expected = ["--no-mask", "-m", f"u:{uid}:rw", "--", node]
for index, record in enumerate(records, start=1):
    arguments = [argument.decode() for argument in record.split(b"\0") if argument]
    if arguments != expected:
        raise SystemExit(
            f"{scenario}: ACL write {index} was {arguments!r}; expected only {expected!r}"
        )
print(f"{scenario}: all {len(records)} ACL writes target only the workflow user entry")
PY
}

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
printf '%s\0' "$@" >> "$CALL_LOG"
printf '\0' >> "$CALL_LOG"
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
assert_uid_only_acl_write_history 'concurrent-mask case'

if [[ "$status" -eq 0 ]]; then
  cat "$fixture/preflight.log" >&2
  printf 'The preflight accepted and overwrote a mask narrowed after its ACL read.\n' >&2
  exit 1
fi
if ! grep -Fxq 'mask=r--' "$acl_state" || ! grep -Fxq 'user=rw-' "$acl_state"; then
  printf 'The UID-only write did not leave the narrowed mask in place.\n' >&2
  cat "$acl_state" >&2
  exit 1
fi
if [[ -e "$accel_log" ]]; then
  printf 'The preflight continued to acceleration after access was narrowed.\n' >&2
  exit 1
fi

printf 'The preflight refused the launch, preserved the concurrent r-- mask, and did not start acceleration.\n'

run_no_mask_case() {
  local case_helper="$1"
  local status=0
  chmod 000 "$node"
  printf 'mask=none\nuser=none\n' > "$acl_state"
  rm -f "$call_log" "$accel_log"
  PATH="$bin:$PATH" \
  ACL_STATE="$acl_state" \
  CALL_LOG="$call_log" \
  ACCEL_LOG="$accel_log" \
  KVM_NODE="$node" \
  EFFECTIVE_UID="$(id -u)" \
  SIMULATE_MASK_NARROWING=no \
  ANDROID_SDK_ROOT="$sdk" \
  "$case_helper" > "$fixture/no-mask.log" 2>&1 || status=$?
  assert_uid_only_acl_write_history 'no-mask case' || return 1
  if [[ "$status" -ne 0 ]]; then
    cat "$fixture/no-mask.log" >&2
    printf 'The preflight did not grant access when no mask existed and owning-group permissions were sufficient.\n' >&2
    return 1
  fi
  if ! grep -Fxq 'mask=rw-' "$acl_state" || ! grep -Fxq 'user=rw-' "$acl_state"; then
    printf 'The no-mask grant did not retain the owning-group permissions.\n' >&2
    cat "$acl_state" >&2
    return 1
  fi
  if [[ ! -e "$accel_log" ]]; then
    printf 'The preflight did not continue after the safe no-mask grant.\n' >&2
    cat "$fixture/no-mask.log" >&2
    return 1
  fi
  printf 'The preflight granted access using unchanged owning-group permissions when no mask existed.\n'
}

run_no_mask_case "$helper"

mask_rewriting_helper="$fixture/prepare-emulator-kvm-mask-rewrite.sh"
python3 - "$helper" "$mask_rewriting_helper" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text()
old = 'sudo setfacl --no-mask -m "u:$(id -u):rw" -- "$node"'
new = 'sudo setfacl --no-mask -m "u:$(id -u):rw,m::$preserved_mask" -- "$node"'
if source.count(old) != 1:
    raise SystemExit("Expected one UID-only no-mask ACL write to mutate")
Path(sys.argv[2]).write_text(source.replace(old, new, 1))
PY
chmod +x "$mask_rewriting_helper"
if run_no_mask_case "$mask_rewriting_helper" > "$fixture/no-mask-mask-rewrite.log" 2>&1; then
  printf 'The no-mask case accepted a helper that explicitly rewrites the inherited mask.\n' >&2
  exit 1
fi
if ! grep -Fq 'm::rw-' "$fixture/no-mask-mask-rewrite.log"; then
  cat "$fixture/no-mask-mask-rewrite.log" >&2
  printf 'The no-mask case failed without detecting the explicit mask rewrite.\n' >&2
  exit 1
fi
cat "$fixture/no-mask-mask-rewrite.log"
printf 'The no-mask case independently rejected a helper that explicitly rewrites the inherited mask.\n'
