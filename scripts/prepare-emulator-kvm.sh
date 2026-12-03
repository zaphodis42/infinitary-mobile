#!/usr/bin/env bash
set -euo pipefail

log_kvm_snapshot() {
  local node="$1"
  local label="$2"
  local acl="$3"
  printf 'KVM snapshot (%s):\n' "$label" >&2
  stat -Lc 'KVM device: type=%F mode=%a owner=%u group=%g device=%d inode=%i rdev=%t:%T ctime=%z' -- "$node" >&2
  printf '%s\n' "$acl" >&2
  if command -v udevadm >/dev/null 2>&1; then
    local tags
    tags="$(udevadm info --query=property --name "$node" 2>/dev/null | awk -F= '$1 == "TAGS" { print $2; found = 1; exit } END { if (!found) print "unavailable" }')" || tags=unavailable
    printf 'KVM udev tags: %s\n' "$tags" >&2
  else
    printf 'KVM udev tags: unavailable\n' >&2
  fi
}

prepare_emulator_kvm_for_node() {
  local node="$1"
  local acl_before
  local mask_before
  local group_permissions
  local preserved_mask
  local acl_after
  local mask_after
  local accel

  if ! acl_before="$(getfacl -n -p -- "$node")"; then
    printf 'Could not read the KVM device ACL; refusing to change permissions.\n' >&2
    return 1
  fi
  log_kvm_snapshot "$node" 'before access check' "$acl_before"

  if [[ ! -r "$node" || ! -w "$node" ]]; then
    mask_before="$(awk -F: '$1 == "mask" && $2 == "" { print $3; exit }' <<< "$acl_before")"
    group_permissions="$(awk -F: '$1 == "group" && $2 == "" { print $3; exit }' <<< "$acl_before")"
    preserved_mask="${mask_before:-$group_permissions}"
    if [[ -z "$preserved_mask" || "$preserved_mask" != *r* || "$preserved_mask" != *w* ]]; then
      printf 'KVM ACL cannot grant read/write without widening existing access; refusing to change permissions.\n' >&2
      return 1
    fi

    # Keep the shared mask unchanged so existing user and group entries retain their effective rights.
    sudo setfacl --no-mask -m "u:$(id -u):rw" -- "$node"
    if ! acl_after="$(getfacl -n -p -- "$node")"; then
      printf 'Could not verify the KVM ACL after the scoped grant.\n' >&2
      return 1
    fi
    log_kvm_snapshot "$node" 'after scoped access grant' "$acl_after"
    mask_after="$(awk -F: '$1 == "mask" && $2 == "" { print $3; exit }' <<< "$acl_after")"
    if [[ "$mask_after" != "$preserved_mask" ]]; then
      printf 'KVM ACL mask changed unexpectedly; refusing to continue.\n' >&2
      return 1
    fi
  fi

  if [[ ! -r "$node" || ! -w "$node" ]]; then
    printf 'KVM device remains unreadable or unwritable after preflight.\n' >&2
    return 1
  fi
  if [[ -z "${ANDROID_SDK_ROOT:-}" || ! -x "$ANDROID_SDK_ROOT/emulator/emulator" ]]; then
    printf 'Missing pinned Android emulator executable under ANDROID_SDK_ROOT.\n' >&2
    return 1
  fi

  accel="$(LC_ALL=C "$ANDROID_SDK_ROOT/emulator/emulator" -accel-check 2>&1)" || { printf '%s\n' "$accel" >&2; return 1; }
  printf '%s\n' "$accel"
  grep -Eq '^KVM.*is installed and usable' <<< "$accel"
}

prepare_emulator_kvm() {
  local node=/dev/kvm
  id >&2
  if [[ ! -c "$node" ]]; then
    printf 'KVM character device missing or invalid: %s\n' "$node" >&2
    ls -ld "$node" /sys/class/misc/kvm /sys/class/misc/kvm/dev >&2 || true
    grep -m1 -woE 'vmx|svm' /proc/cpuinfo >&2 || true
    exit 1
  fi

  prepare_emulator_kvm_for_node "$node"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  prepare_emulator_kvm
fi
