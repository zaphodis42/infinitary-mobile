#!/usr/bin/env bash
set -euo pipefail

if [[ -n "${JAVA_HOME:-}" ]]; then
  java="$JAVA_HOME/bin/java"
else
  java="$(command -v java || true)"
fi
if [[ -z "$java" || ! -x "$java" ]]; then
  printf 'Install Temurin JDK 17.0.21.1+2 and set JAVA_HOME.\n' >&2
  exit 1
fi

version_output="$("$java" -version 2>&1)"
if ! grep -Fq 'version "17.0.21"' <<< "$version_output" || \
   ! grep -Fq 'Temurin-17.0.21+2' <<< "$version_output"; then
  printf 'Expected Temurin 17.0.21.1+2; found:\n%s\n' "$version_output" >&2
  exit 1
fi
printf '%s\n' "$version_output"
printf 'Temurin JDK 17.0.21.1+2 verified.\n'
