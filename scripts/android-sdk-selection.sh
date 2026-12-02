canonicalize_android_sdk_directory() {
  local path="$1"
  [[ -d "$path" ]] || return 1
  (cd -P "$path" && pwd -P)
}

resolve_android_sdk_root() {
  local project_root="${1:?Pass the Android project root}"
  local helper_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  local local_properties="$project_root/local.properties"
  local java_bin="${JAVA_HOME:+$JAVA_HOME/bin/java}"
  local property_result=''
  local property_present='0'
  local property_path=''
  local sdk_root=''
  local sdk_source=''
  local candidate=''
  local normalized_path=''
  local index=0
  local -a sdk_paths=()
  local -a sdk_sources=()

  if [[ -f "$local_properties" ]]; then
    if [[ -z "$java_bin" ]]; then
      java_bin="$(command -v java || true)"
    fi
    if [[ -z "$java_bin" || ! -x "$java_bin" ]]; then
      printf 'Java is required to read local.properties with Java Properties. Set JAVA_HOME.\n' >&2
      return 1
    fi
    property_result="$("$java_bin" "$helper_dir/ReadLocalProperties.java" "$local_properties")"
    if [[ "$property_result" != *$'\t'* ]]; then
      printf 'Could not read sdk.dir from local.properties.\n' >&2
      return 1
    fi
    property_present="${property_result%%$'\t'*}"
    property_path="${property_result#*$'\t'}"
    if [[ "$property_present" == '1' ]]; then
      if [[ -z "$property_path" ]]; then
        printf 'local.properties sdk.dir is empty.\n' >&2
        return 1
      fi
      sdk_paths+=("$property_path")
      sdk_sources+=("local.properties sdk.dir")
    fi
  fi

  if [[ -n "${ANDROID_HOME:-}" ]]; then
    sdk_paths+=("$ANDROID_HOME")
    sdk_sources+=(ANDROID_HOME)
  fi
  if [[ -n "${ANDROID_SDK_ROOT:-}" ]]; then
    sdk_paths+=("$ANDROID_SDK_ROOT")
    sdk_sources+=(ANDROID_SDK_ROOT)
  fi
  if [[ "${#sdk_paths[@]}" -eq 0 ]]; then
    printf 'Set ANDROID_HOME or ANDROID_SDK_ROOT, or configure sdk.dir in local.properties.\n' >&2
    return 1
  fi

  for index in "${!sdk_paths[@]}"; do
    candidate="${sdk_paths[$index]}"
    if [[ "$candidate" != /* ]]; then
      candidate="$project_root/$candidate"
    fi
    normalized_path="$(canonicalize_android_sdk_directory "$candidate" 2>/dev/null || true)"
    if [[ -z "$normalized_path" ]]; then
      printf 'Configured Android SDK path from %s does not exist: %s\n' "${sdk_sources[$index]}" "$candidate" >&2
      return 1
    fi
    if [[ -z "$sdk_root" ]]; then
      sdk_root="$normalized_path"
      sdk_source="${sdk_sources[$index]}"
    elif [[ "$sdk_root" != "$normalized_path" ]]; then
      printf 'Conflicting Android SDK selections: %s resolves to %s, while %s resolves to %s.\n' \
        "$sdk_source" "$sdk_root" "${sdk_sources[$index]}" "$normalized_path" >&2
      return 1
    fi
  done

  printf '%s\n' "$sdk_root"
}
