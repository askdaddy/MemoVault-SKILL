#!/usr/bin/env bash
# Bash 3.2. Resolve physical paths before using a vault reference. The caller
# chooses a trusted root. A fixture has its own read-only root during eval.

mm_path_component() {
  case "$1" in ''|.|..|*/*|*[[:cntrl:]]*) return 1 ;; esac
}

mm_path_syntax() {
  case "/$1/" in */../*|*[[:cntrl:]]*) return 1 ;; esac
}

# Resolve an existing directory or file, or append only missing components
# to the nearest existing physical directory. Never create while validating.
mm_path_physical() (
  local path="$1" suffix="" link="" count=0 dir leaf
  unset CDPATH
  while :; do
    case "$path" in /*) ;; *) return 1 ;; esac
    case "$path" in *[[:cntrl:]]*) return 1 ;; esac
    if [ -d "$path" ]; then
      cd -P -- "$path" 2>/dev/null || return 1
      case "$PWD" in *[[:cntrl:]]*) return 1 ;; esac
      printf '%s' "${PWD%/}$suffix"
      return 0
    fi
    dir="${path%/*}"
    leaf="${path##*/}"
    [ -n "$dir" ] || dir=/
    if [ -L "$path" ]; then
      count=$((count + 1))
      [ "$count" -le 40 ] && [ -e "$path" ] || return 1
      # A final sentinel preserves trailing newlines for validation.
      link="$(readlink "$path" && printf .)" || return 1
      link="${link%$'\n.'}"
      case "$link" in
        /*) path="$link" ;;
        *) path="$dir/$link" ;;
      esac
      continue
    fi
    if [ -e "$path" ]; then
      [ -f "$path" ] && [ -z "$suffix" ] || return 1
      # A multiply linked inode cannot be proven private to this vault.
      local links
      links="$(LC_ALL=C ls -ldn "$path" | awk 'NR==1 {print $2}')" || return 1
      [ "$links" = 1 ] || return 1
    fi
    mm_path_component "$leaf" || return 1
    suffix="/$leaf$suffix"
    path="$dir"
  done
)

mm_path_root() {
  case "$MM_VAULT" in /*) ;; *) MM_VAULT="$PWD/$MM_VAULT" ;; esac
  while [ "$MM_VAULT" != / ] && [[ "$MM_VAULT" == */ ]]; do MM_VAULT="${MM_VAULT%/}"; done
  [ ! -e "$MM_VAULT" ] || [ -d "$MM_VAULT" ] || return 1
  MM_PHYSICAL="$(mm_path_physical "$MM_VAULT")" || return 1
  [ -n "$MM_PHYSICAL" ] && [ "$MM_PHYSICAL" != / ]
}

# Compare on a directory boundary. Keep the configured spelling for logs.
mm_path_resolve() {
  local path="$1" physical
  # A trusted root may include a parent segment. Only the reference
  # beneath that root is user data.
  case "$path" in
    "$MM_VAULT"|"$MM_VAULT"/*) mm_path_syntax "${path#"$MM_VAULT"}" || return 1 ;;
    "$MM_PHYSICAL"|"$MM_PHYSICAL"/*) mm_path_syntax "${path#"$MM_PHYSICAL"}" || return 1 ;;
    *) return 1 ;;
  esac
  physical="$(mm_path_physical "$path")" || return 1
  case "$physical" in
    "$MM_PHYSICAL"|"$MM_PHYSICAL"/*) printf '%s' "$MM_VAULT${physical#"$MM_PHYSICAL"}" ;;
    *) return 1 ;;
  esac
}

mm_path_require() {
  mm_path_resolve "$1" >/dev/null || mm_die "unsafe vault path"
}

# Validate exceptional entries before streaming directory contents to grep,
# awk or the link rewriter. find does not follow nested links. Use NUL records
# here because downstream line-oriented readers must reject split filenames.
mm_path_tree() {
  local dir="$1" entry
  mm_path_require "$dir"
  [ -d "$dir" ] || return 0
  find -H "$dir" \( -type l -o \( -type f -links +1 \) -o -name '*[[:cntrl:]]*' \) -print0 |
    while IFS= read -r -d '' entry; do
      mm_path_resolve "$entry" >/dev/null || exit 1
    done || mm_die "unsafe or unreadable vault tree"
}

mm_path_start() {
  mm_path_root || mm_die "invalid vault root"
  # Do not inherit switches that can change recursive search policy.
  unset RIPGREP_CONFIG_PATH GREP_OPTIONS
  mm_path_require "$MM_VAULT/brain"
  mm_path_require "$MM_VAULT/daily"
  mm_path_require "$MM_VAULT/.memovault"
  mm_path_require "$MM_VAULT/.memovault/ledger.log"
  case "$1" in
    health|stats) mm_path_require "$MM_VAULT/.memovault/health-snap.log" ;;
  esac
  case "$1" in
    backlinks|recall|eval) mm_path_tree "$MM_VAULT" ;;
    search|tags|tag|by-tag|moc|by-heat|suggest|health|stats|dedupe|move|rename|snip|snippet|orphans|unresolved)
      mm_path_tree "$MM_VAULT/brain"
      mm_path_tree "$MM_VAULT/daily" ;;
  esac
}
