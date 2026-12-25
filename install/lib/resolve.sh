#!/usr/bin/env bash
# install/lib/resolve.sh - shared version + upgrade tree selection.
# Sourced by install/install.sh and (when present) scripts/memovault.sh.
# Bash 3.2 compatible. No emoji. No set -e.

# True if $1 looks like a complete MemoVault-SKILL checkout.
mm_is_full_tree() {
  local r="${1:-}"
  [ -n "$r" ] \
    && [ -f "$r/VERSION" ] \
    && [ -f "$r/SKILL.md" ] \
    && [ -f "$r/install/targets.sh" ] \
    && [ -f "$r/scripts/memovault.sh" ]
}

# Print VERSION contents or empty.
mm_version_of() {
  local dir="$1"
  [ -f "$dir/VERSION" ] && { cat "$dir/VERSION" 2>/dev/null; return; }
  printf ''
}

# Canonical SemVer core only. Compare decimal strings without octal parsing
# or signed integer overflow on very large components.
mm_valid_version() {
  local LC_ALL=C re='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
  [[ "$1" =~ $re ]]
}

mm_vercmp() {
  local a="$1" b="$2" x y LC_ALL=C
  mm_valid_version "$a" && mm_valid_version "$b" || return 1
  while [ "$a" != "$b" ]; do
    x="${a%%.*}"
    y="${b%%.*}"
    if [ "$x" != "$y" ]; then
      if [ "${#x}" -gt "${#y}" ] || { [ "${#x}" = "${#y}" ] && [[ "$x" > "$y" ]]; }; then
        printf newer
      else
        printf older
      fi
      return 0
    fi
    a="${a#*.}"
    b="${b#*.}"
  done
  printf equal
}

# Cache path used for explicit offline development.
mm_cache_repo_path() {
  printf '%s' "${MEMOVAULT_CACHE_REPO:-$HOME/.cache/memovault/repo}"
}

# Read default vault path baked into env.sh (${AGENT_MEMO_VAULT:-PATH}).
# Prints PATH or empty.
mm_read_env_vault_default() {
  local envf="${1:-}" line
  [ -f "$envf" ] || { printf ''; return 0; }
  line="$(grep -m 1 '^export AGENT_MEMO_VAULT=' "$envf" 2>/dev/null)" ||
    { [ "$?" = 1 ] || return 1; }
  [ -n "$line" ] || { printf ''; return 0; }
  # Forms: ${AGENT_MEMO_VAULT:-/path} or ${AGENT_MEMO_VAULT:-"$HOME/..."} etc.
  case "$line" in
    *'${AGENT_MEMO_VAULT:-'*)
      line="${line#*\$\{AGENT_MEMO_VAULT:-}"
      line="${line%%\}*}"
      line="${line#\"}"
      line="${line%\"}"
      line="${line#\'}"
      line="${line%\'}"
      printf '%s' "$line"
      ;;
    *)
      printf ''
      ;;
  esac
}

# Pick upgrade source tree (strategy B).
# Env:
#   MM_RESOLVE_SOURCE  installed skill dir (required for origin)
#   MM_RESOLVE_ROOT    current installer ROOT (optional)
#   MEMOVAULT_DEV_REPO forces pick when it is a full tree
# Prints absolute path on stdout. Returns 1 if none.
mm_pick_upgrade_tree() {
  local source="${MM_RESOLVE_SOURCE:-}" root="${MM_RESOLVE_ROOT:-}"
  local p origin cache cand_list="" best="" best_ver="" best_rank=0
  local v rel rank path

  p="${MEMOVAULT_DEV_REPO:-}"
  if [ -n "$p" ]; then
    if mm_is_full_tree "$p"; then
      printf 'upgrade: picked=%s ver=%s (forced MEMOVAULT_DEV_REPO)\n' "$p" "$(mm_version_of "$p")" >&2
      printf '%s' "$p"
      return 0
    fi
    return 1
  fi

  origin=""
  if [ -n "$source" ] && [ -f "$source/.source-origin" ]; then
    origin="$(cat "$source/.source-origin" 2>/dev/null)"
  fi
  cache="$(mm_cache_repo_path)"

  # Collect unique full trees with tie-break rank: ROOT=3 origin=2 cache=1
  for path in "$root" "$origin" "$cache"; do
    [ -n "$path" ] || continue
    [ -d "$path" ] || continue
    mm_is_full_tree "$path" || continue
    case "|$cand_list|" in
      *"|$path|"*) continue ;;
    esac
    cand_list="${cand_list}|$path"
  done

  if [ -z "$cand_list" ]; then
    return 1
  fi

  # Strip leading |
  cand_list="${cand_list#|}"

  local IFS='|'
  # shellcheck disable=SC2086
  set -- $cand_list
  for path in "$@"; do
    [ -n "$path" ] || continue
    v="$(mm_version_of "$path")"
    mm_valid_version "$v" || continue
    rank=1
    [ "$path" = "$cache" ] && rank=1
    [ -n "$origin" ] && [ "$path" = "$origin" ] && rank=2
    [ -n "$root" ] && [ "$path" = "$root" ] && rank=3
    if [ -z "$best" ]; then
      best="$path"
      best_ver="$v"
      best_rank=$rank
      continue
    fi
    rel="$(mm_vercmp "$v" "$best_ver")"
    if [ "$rel" = newer ]; then
      best="$path"
      best_ver="$v"
      best_rank=$rank
    elif [ "$rel" = equal ] && [ "$rank" -gt "$best_rank" ]; then
      best="$path"
      best_ver="$v"
      best_rank=$rank
    fi
  done

  [ -n "$best" ] || return 1

  printf 'upgrade: picked=%s ver=%s (candidates: %s)\n' "$best" "$best_ver" "$cand_list" >&2
  printf '%s' "$best"
  return 0
}

# Resolve installer script path for helper upgrade. Args: skill_source
# Prints path or returns 1.
mm_find_installer() {
  local source="${1:-}" origin cache
  [ -n "$source" ] || return 1
  if [ -f "$source/install/install.sh" ]; then
    printf '%s' "$source/install/install.sh"
    return 0
  fi
  if [ -f "$source/.source-origin" ]; then
    origin="$(cat "$source/.source-origin" 2>/dev/null)"
    if [ -n "$origin" ] && [ -f "$origin/install/install.sh" ]; then
      printf '%s' "$origin/install/install.sh"
      return 0
    fi
  fi
  cache="$(mm_cache_repo_path)"
  if [ -f "$cache/install/install.sh" ]; then
    printf '%s' "$cache/install/install.sh"
    return 0
  fi
  return 1
}
