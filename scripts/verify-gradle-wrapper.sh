#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
expected='81a82aaea5abcc8ff68b3dfcb58b3c3c429378efd98e7433460610fecd7ae45f'
actual="$(sha256sum "$root/gradle/wrapper/gradle-wrapper.jar" | cut -d ' ' -f 1)"
if [[ "$actual" != "$expected" ]]; then
  printf 'Gradle wrapper JAR checksum mismatch: expected %s, found %s\n' "$expected" "$actual" >&2
  exit 1
fi
printf 'Gradle wrapper JAR SHA-256 verified: %s\n' "$actual"
