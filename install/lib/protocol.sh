#!/usr/bin/env bash
# Offline, read-only diagnostics. Sourced only by the executing installer.
# Never source, run or print anything from the inspected tree.

mm_protocol_args() {
  local check=0 source_set=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --check-protocol) [ "$check" = 0 ] || return 1; check=1 ;;
      --agent)
        [ -z "$selection" ] && mm_target_kind "${2:-}" >/dev/null || return 1
        selection="$2"; shift ;;
      --all) [ -z "$selection" ] || return 1; selection=all ;;
      --source)
        [ "$source_set" = 0 ] || return 1
        case "${2:-}" in ""|-*) return 1 ;; esac
        source_set=1; SOURCE="$2"; shift ;;
      --source-spelling)
        [ -z "$spelling" ] || return 1
        case "${2:-}" in /*) spelling="$2"; shift ;; *) return 1 ;; esac ;;
      *) return 1 ;;
    esac
    shift
  done
  [ "$check" = 1 ]
}

# Check components in traversal order. Do not follow a link to inspect the
# next component. Keep the original spelling for placeholder substitution.
mm_protocol_path() {
  local rest="$1" prefix="" part
  case "$rest" in
    /*) ;;
    *) rest="$(pwd -P)/$rest" ;;
  esac
  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    if [ "$part" = "$rest" ]; then rest=""; else rest="${rest#*/}"; fi
    # Leave parent segments in place. A link or inaccessible component
    # before /../ must fail the same checks as any other component.
    case "$part" in ""|.) continue ;; esac
    prefix="$prefix/$part"
    if [ -L "$prefix" ]; then
      # macOS exposes its system temporary directories via these aliases.
      case "$OSTYPE:$prefix" in
        darwin*:/tmp|darwin*:/var)
          [ "$prefix" -ef "/private$prefix" ] || { printf unsafe; return; }
          prefix="/private$prefix" ;;
        *) printf unsafe; return ;;
      esac
    fi
    [ -e "$prefix" ] || { printf missing; return; }
    if [ -n "$rest" ]; then
      [ -d "$prefix" ] || { printf unsafe; return; }
      [ -x "$prefix" ] || { printf unreadable; return; }
    fi
  done
  if [ "${2:-}" = directory ]; then
    [ -d "$1" ] && [ -x "$1" ] || { printf unsafe; return; }
    printf ready
    return
  fi
  [ -f "$prefix" ] || { printf unsafe; return; }
  [ -r "$prefix" ] || { printf unreadable; return; }
  printf ready
}

mm_protocol_reference() {
  local tree="$1" rc
  [ "$(mm_protocol_path "$tree/VERSION")" = ready ] || mm_protocol_error source_unavailable
  mm_protocol_catalog "$tree" > "$work/catalog" || {
    rc=$?
    [ "$rc" != 2 ] || mm_protocol_error checksum_unavailable
    mm_protocol_error catalog_invalid
  }
}

# Read stable defaults literally. The vault itself is never opened or probed.
mm_protocol_source() {
  local stored file
  case "$SOURCE" in ""|-*) mm_protocol_error source_unavailable ;; esac
  mm_protocol_reference "$ROOT"
  if [ "$ROOT" != "$SOURCE" ]; then
    mm_protocol_reference "$SOURCE"
    for file in VERSION install/adapters/protocol.tsv; do
      cmp -s "$ROOT/$file" "$SOURCE/$file" || {
        [ "$?" != 1 ] || mm_protocol_error source_mismatch
        mm_protocol_error comparison_failed
      }
    done
  fi
  skill_version="$(mm_version_of "$SOURCE")" && mm_valid_version "$skill_version" &&
    printf '%s\n' "$skill_version" | cmp -s - "$SOURCE/VERSION" ||
    mm_protocol_error source_unavailable

  HELPER="$SOURCE/scripts/memovault.sh"
  [ "$(mm_protocol_path "$HELPER")" = ready ] && [ -x "$HELPER" ] && [ -s "$HELPER" ] &&
    [ "$(mm_protocol_path "$SOURCE/SKILL.md")" = ready ] &&
    mm_file_has "$SOURCE/SKILL.md" "Memory protocol" || mm_protocol_error source_unavailable
  case "$(mm_protocol_path "$SOURCE/env.sh")" in
    missing) ;;
    ready)
      stored="$(mm_read_env_vault_default "$SOURCE/env.sh")" || mm_protocol_error source_unavailable
      VAULT="${stored:-$VAULT}" ;;
    *) mm_protocol_error source_unavailable ;;
  esac

  # Only an explicit spelling of this directory can change rendering.
  # Check its components before testing identity. Never read a second tree.
  if [ -n "$spelling" ]; then
    [ "$(mm_protocol_path "$spelling" directory)" = ready ] || mm_protocol_error spelling_unavailable
    [ "$spelling" -ef "$SOURCE" ] || mm_protocol_error spelling_mismatch
    [ "$spelling" != "$SOURCE" ] || spelling=""
  fi
}

# agent, kind, expected and detected are local to mm_protocol_one.
mm_protocol_result() {
  printf 'agent=%s kind=%s skill_version=%s expected=%s detected=%s status=%s reason=%s next=%s runtime=unverified\n' \
    "$agent" "$kind" "$skill_version" "$expected" "$detected" "$1" "$2" "$3"
  case "$1" in
    current|inline_current|native) return 0 ;;
    stale|drift|missing|invalid) return 1 ;;
    *) return 2 ;;
  esac
}

mm_protocol_one() {
  local agent="$1" kind expected=unknown detected=unknown actual state bounds rows rev header body rc next
  local render_source
  kind="$(mm_target_kind "$agent")" || mm_protocol_error catalog_invalid
  if [ "$kind" = native ]; then
    expected=na; detected=na
    mm_protocol_result native shared_source check_client
    return
  fi

  # One checked read supplies both the expected revision and all references.
  rows="$(awk -v a="$agent" '$1==a { print $2, $3, $4 }' "$work/catalog")" && [ -n "$rows" ] ||
    { mm_protocol_result unavailable catalog_read_failed inspect; return; }
  expected="${rows%% *}"
  actual="$(mm_target_path "$agent")" || mm_protocol_error catalog_invalid
  state="$(mm_protocol_path "$actual")"
  case "$state" in
    ready) ;;
    missing) mm_protocol_result missing file_missing check_install; return ;;
    unsafe) mm_protocol_result unsafe unsafe_path inspect; return ;;
    *) mm_protocol_result unreadable access_denied inspect; return ;;
  esac

  if [ "$kind" = agents ]; then
    # BSD awk can truncate a marker line at NUL. Mask it only for scanning.
    bounds="$(tr '\000' '?' < "$actual" | mm_protocol_bounds - 1)" || {
      mm_protocol_result unreadable read_failed inspect; return
    }
    case "$bounds" in
      missing) mm_protocol_result missing block_missing check_install; return ;;
      invalid) mm_protocol_result invalid broken_markers repair; return ;;
    esac
    # Preserve every interior byte, including the last line terminator.
    head -n "$((${bounds#* } - 1))" "$actual" | tail -n "+$((${bounds% *} + 1))" > "$work/interior" ||
      { mm_protocol_result unavailable extraction_failed inspect; return; }
    actual="$work/interior"
  elif [ "$kind" = skill ]; then
    cmp -s "$actual" "$SOURCE/SKILL.md"
    case "$?" in
      0) expected=na; detected=na; mm_protocol_result inline_current inline_exact none; return ;;
      1) ;;
      *) mm_protocol_result unavailable comparison_failed inspect; return ;;
    esac
  fi

  # Exhaust exact matches (including history) before explaining drift.
  for render_source in "$SOURCE" "$spelling"; do
    [ -n "$render_source" ] || break
    while read -r rev header body; do
      (
        SOURCE="$render_source"
        HELPER="$SOURCE/scripts/memovault.sh"
        mm_compose "$header" "$body"
      ) > "$work/rendered" || { mm_protocol_result unavailable render_failed inspect; return; }
      cmp -s "$work/rendered" "$actual"
      rc=$?
      [ "$rc" != 1 ] || continue
      [ "$rc" = 0 ] || { mm_protocol_result unavailable comparison_failed inspect; return; }
      if [ "$render_source" != "$SOURCE" ]; then
        if [ "$rev" = "$expected" ]; then
          mm_protocol_result drift source_spelling_current review
        else
          mm_protocol_result drift source_spelling_historical review
        fi
        return
      fi
      detected="$rev"
      if [ "$rev" = "$expected" ]; then
        mm_protocol_result current exact none
      else
        next=preview_stdout
        [ "$kind" != agents ] || next=preview_refresh
        mm_protocol_result stale historical "$next"
      fi
      return
    done <<< "$rows" || { mm_protocol_result unavailable catalog_read_failed inspect; return; }
  done
  mm_protocol_result drift unrecognized review
}

mm_check_protocol() (
  local selection="" spelling="" skill_version item rc result=0
  export LC_ALL=C
  mm_protocol_args "$@" || mm_protocol_error invalid_arguments
  command -v cmp >/dev/null || mm_protocol_error comparison_failed
  case "$selection" in ""|all) selection="$(mm_target_list)" ;; esac
  umask 077
  work="$(mktemp -d "${TMPDIR:-/tmp}/memovault-check.XXXXXX")" || mm_protocol_error temporary_unavailable
  trap 'rm -rf -- "$work"' EXIT
  trap 'exit 2' HUP INT TERM
  mm_protocol_source
  for item in $selection; do
    mm_protocol_one "$item"
    rc=$?
    [ "$result" -ge "$rc" ] || result="$rc"
  done
  exit "$result"
)
