#!/usr/bin/env bash
set -euo pipefail

: "${RUNNER_TEMP:?This installer is for an isolated CI runner}"
: "${GITHUB_ENV:?GitHub Actions must be able to export JAVA_HOME}"
: "${GITHUB_PATH:?GitHub Actions must be able to extend PATH}"

archive="$RUNNER_TEMP/temurin-17.0.21.1+2-linux-x64.tar.gz"
install_dir="$RUNNER_TEMP/temurin-17.0.21.1+2"
url='https://github.com/adoptium/temurin17-binaries/releases/download/jdk-17.0.21.1%2B2/OpenJDK17U-jdk_x64_linux_hotspot_17.0.21.1_2.tar.gz'
sha256='0b0ac5eab6db6abaec68c9913bcddb31321e5da411c45073d520d9c125e6f7b4'

curl --fail --location --silent --show-error --max-time 600 "$url" --output "$archive"
printf '%s  %s\n' "$sha256" "$archive" | sha256sum --check --status
mkdir -p "$install_dir"
tar --extract --gzip --file "$archive" --directory "$install_dir" --strip-components=1 --no-same-owner
rm "$archive"

grep -Fqx 'JAVA_VERSION="17.0.21.1"' "$install_dir/release"
grep -Fqx 'IMPLEMENTOR="Eclipse Adoptium"' "$install_dir/release"
grep -Fqx 'IMPLEMENTOR_VERSION="Temurin-17.0.21.1+2"' "$install_dir/release"
"$install_dir/bin/java" -version
printf 'JAVA_HOME=%s\n' "$install_dir" >> "$GITHUB_ENV"
printf '%s\n' "$install_dir/bin" >> "$GITHUB_PATH"
