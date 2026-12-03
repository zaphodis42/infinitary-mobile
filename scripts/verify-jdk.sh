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
expected_runtime='OpenJDK Runtime Environment Temurin-17.0.21.1+2 (build 17.0.21.1+2)'
runtime_line="$(grep '^OpenJDK Runtime Environment ' <<< "$version_output" || true)"
java_home="${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$java")")")}"
release_file="$java_home/release"
if ! grep -Fq 'version "17.0.21.1"' <<< "$version_output" || \
   [[ "$runtime_line" != "$expected_runtime" ]] || \
   ! grep -Fqx 'IMPLEMENTOR_VERSION="Temurin-17.0.21.1+2"' "$release_file"; then
  printf 'Expected Temurin 17.0.21.1+2; found:\n%s\n' "$version_output" >&2
  exit 1
fi
printf '%s\n' "$version_output"
printf 'Temurin JDK 17.0.21.1+2 verified.\n'
