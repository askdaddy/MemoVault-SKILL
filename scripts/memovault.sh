#!/usr/bin/env bash
# memovault.sh - MemoVault entry point.
# Preflight + subcommand dispatch. Pure local filesystem skill (shell-only
# runtime): all operations read and write markdown directly under
# $AGENT_MEMO_VAULT. The official Obsidian CLI is no longer a runtime
# dependency; Obsidian is only for humans browsing the vault.
# No emoji. Never writes outside $AGENT_MEMO_VAULT.

set -uo pipefail

# --- core utilities -------------------------------------------------------

mm_today() { date +%Y-%m-%d; }

mm_die() { printf 'memovault: %s\n' "$*" >&2; exit 1; }

mm_log() { printf 'memovault: %s\n' "$*" >&2; }

mm_resolve_root() {
  local src="${BASH_SOURCE[0]}"
  printf '%s' "$(cd "$(dirname "$src")" && pwd)"
}

# --- environment ----------------------------------------------------------

MM_ROOT="$(mm_resolve_root)"
MM_SOURCE="$(cd "$MM_ROOT/.." && pwd)"            # skill source dir

# Release utilities are optional for legacy minimal copies.
if [ -f "$MM_SOURCE/install/lib/resolve.sh" ]; then
  # shellcheck source=/dev/null
  . "$MM_SOURCE/install/lib/resolve.sh"
fi
if [ -f "$MM_SOURCE/install/lib/release.sh" ]; then
  . "$MM_SOURCE/install/lib/release.sh"
fi

# Source runtime config (vault path) so it applies to every caller.
if [ "${1:-}" != bench ] && [ -f "$MM_SOURCE/env.sh" ]; then
  . "$MM_SOURCE/env.sh"
fi

MM_VAULT="${AGENT_MEMO_VAULT:-$HOME/.agent-memo-vault}"

# shellcheck source=lib/path.sh
. "$MM_ROOT/lib/path.sh" || exit 1
# shellcheck source=lib/relations.sh
[ -s "$MM_ROOT/lib/relations.awk" ] && [ -s "$MM_ROOT/lib/relations.sh" ] &&
  . "$MM_ROOT/lib/relations.sh" || mm_die "incomplete relation runtime"
# shellcheck source=lib/fs.sh
. "$MM_ROOT/lib/fs.sh"
# shellcheck source=lib/rewrite.sh
[ -s "$MM_ROOT/lib/rewrite.awk" ] && [ -s "$MM_ROOT/lib/rewrite.sh" ] &&
  . "$MM_ROOT/lib/rewrite.sh" || mm_die "incomplete relocation runtime"
# shellcheck source=lib/classify.sh
. "$MM_ROOT/lib/classify.sh"
# shellcheck source=lib/obs.sh
. "$MM_ROOT/lib/obs.sh"
# shellcheck source=lib/eval.sh
. "$MM_ROOT/lib/eval.sh"
# shellcheck source=lib/snip.sh
. "$MM_ROOT/lib/snip.sh"

# MM_FORCE_FS is deprecated. The runtime is always shell/fs now; if a caller
# still exports it (e.g. an old env.sh or e2e harness), warn once and ignore.
if [ "${MM_FORCE_FS:-0}" = 1 ]; then
  mm_log "MM_FORCE_FS is deprecated and ignored (runtime is always shell)" >&2
fi

# --- preflight ------------------------------------------------------------

# Detect the search backend used by mmfs_search: prefer rg,
# fall back to grep. Print the binary name (rg|grep).
mm_detect_search() {
  if command -v rg >/dev/null 2>&1; then printf 'rg'; else printf 'grep'; fi
}

# Preflight contract (see docs/superpowers/specs/2026-08-04-shell-only-runtime-design.md
# section 4.3). Single machine-readable line plus source. No bin=/app=;
# mode=fs and forced=0 are kept as transitional fields for one minor version
# so older agent stubs that parse the legacy line do not break.
mm_preflight() {
  local search; search="$(mm_detect_search)"
  printf 'runtime=shell mode=fs vault=%s search=%s forced=0\n' "$MM_VAULT" "$search"
  printf 'source=%s\n' "$MM_SOURCE"
  # Local development hints are opt-in. No GitHub or cache access here.
  if [ -n "${MEMOVAULT_DEV_REPO:-}" ] && type mm_vercmp >/dev/null 2>&1; then
    local installed dev
    installed="$(mm_version_of "$MM_SOURCE")"
    dev="$(mm_version_of "$MEMOVAULT_DEV_REPO")"
    if [ "$(mm_vercmp "$dev" "$installed")" = newer ]; then
      printf 'hint: update-available %s %s (development tree)\n' "$installed" "$dev" >&2
    fi
  fi
}

# This is an access snapshot. Never probe permissions by creating a file.
mm_doctor() {
  [ "$#" = 0 ] || mm_die "usage: doctor"
  local search state=ready root="$MM_VAULT" item reason="" result=0
  search="$(mm_detect_search)"
  if ! command -v "$search" >/dev/null 2>&1; then
    search=unavailable
    result=1
    mm_log "install grep or ripgrep for search"
  fi
  case "$root" in
    *[[:cntrl:]]*) root=""; state=invalid ;;
    *)
      if [ ! -e "$root" ] && [ ! -L "$root" ]; then
        state=missing
      elif [ ! -d "$root" ]; then
        state=invalid
      elif [ ! -r "$root" ] || [ ! -x "$root" ]; then
        state=inaccessible
      fi ;;
  esac
  if [ "$state" = ready ]; then
    if ! mm_path_root; then
      state=invalid
    else
      for item in "$MM_VAULT" "$MM_VAULT"/{brain,daily,templates,.memovault}; do
        if [ -d "$item" ] && [ ! -L "$item" ] && [ ! -x "$item" ]; then
          state=inaccessible; break
        fi
        if ! mm_path_resolve "$item" >/dev/null 2>&1; then
          state=invalid; break
        fi
        [ -e "$item" ] || continue
        [ -d "$item" ] || { state=invalid; break; }
        if [ ! -r "$item" ] || [ ! -x "$item" ]; then
          state=inaccessible; break
        fi
        [ -w "$item" ] || state=read-only
      done
    fi
  fi
  case "$state" in
    read-only) reason="read-only access. Writes and ledger operations may fail" ;;
    missing) reason="check AGENT_MEMO_VAULT or initialize the directory explicitly"; result=1 ;;
    invalid) reason="check the vault path, directory types and link boundaries"; result=1 ;;
    inaccessible) reason="check read and traversal permissions on the vault directories"; result=1 ;;
  esac
  printf 'runtime=shell\nstorage=markdown\nvault=%s\nvault_state=%s\nsearch=%s\n' "$root" "$state" "$search"
  printf 'graph=filesystem\nobsidian=optional\nnetwork=not-required\n'
  [ -z "$reason" ] || mm_log "$reason"
  return "$result"
}

mm_version() {
  local v
  v="$(cat "$MM_SOURCE/VERSION")" || return 1
  mm_valid_version "$v" || mm_die "invalid VERSION"
  printf '%s\n' "$v"
}

# A trace identifies one attempt within a caller-managed task.
mm_set_id() {
  local LC_ALL=C pattern='^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$'
  [[ "$2" =~ $pattern ]] || mm_die "expected $1 T.A"
  if [ "$1" = --trace ]; then
    [ -z "$trace" ] || mm_die "duplicate --trace"
    trace="$2"
  else
    [ -z "$parent" ] || mm_die "duplicate --after-miss"
    parent="$2"
  fi
}

# These options describe an already intended action. Validate before any I/O.
mm_check_origin() {
  [ -n "$trace$parent" ] || return 0
  [ "$1" = recall ] && [ -z "$parent" ] && return 0
  [ -n "$trace" ] && [ -n "$parent" ] && [ "$trace" != "$parent" ] &&
    [ "${trace%.*}" = "${parent%.*}" ] || mm_die "expected --trace T.B --after-miss T.A with distinct attempts"
}

mm_cmd_append() {
  [ "$#" -ge 2 ] || mm_die "usage: append <ref> <content> [--trace T.B --after-miss T.A]"
  local ref="$1" content="$2" trace="" parent=""
  shift 2
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --trace|--after-miss) mm_set_id "$1" "${2:-}"; shift 2 ;;
      *) mm_die "append: unknown option $1" ;;
    esac
  done
  mm_check_origin append
  mmfs_append "$ref" "$content" "$trace" "$parent"
}

mm_cmd_access() {
  local action="$1" ref="${2:-}" trace=""
  if [ "$#" -gt 2 ]; then
    [ "$#" -eq 4 ] && [ "$3" = --trace ] || mm_die "usage: $action <ref> [--trace T.A]"
    mm_set_id --trace "$4"
  fi
  if [ "$action" = read ]; then
    mmfs_read "$ref" "$trace"
  else
    mm_obs_cite "$ref" "$trace"
  fi
}

# --- subcommand handlers --------------------------------------------------

mm_cmd_new() {
  [ "$#" -ge 2 ] || mm_die "usage: new <domain> <title>"
  local domain="$1" title="$2"; shift 2
  local tags="" body="" kind="" trace="" parent=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --trace|--after-miss) mm_set_id "$1" "${2:-}"; shift 2 ;;
      --tags) tags="$2"; shift 2 ;;
      --body) body="$2"; shift 2 ;;
      --kind) kind="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  mm_check_origin new
  mmfs_new "$domain" "$title" "$tags" "$body" "$kind" "$trace" "$parent"
}

# Upgrade: delegate to install.sh --upgrade (SOURCE, then origin, then cache).
mm_cmd_upgrade() {
  local installer=""
  if type mm_find_installer >/dev/null 2>&1; then
    installer="$(mm_find_installer "$MM_SOURCE")" || true
  fi
  if [ -z "$installer" ]; then
    if [ -f "$MM_SOURCE/install/install.sh" ]; then
      installer="$MM_SOURCE/install/install.sh"
    elif [ -f "$MM_SOURCE/.source-origin" ]; then
      local origin
      origin="$(cat "$MM_SOURCE/.source-origin" 2>/dev/null)"
      [ -n "$origin" ] && [ -f "$origin/install/install.sh" ] \
        && installer="$origin/install/install.sh"
    fi
  fi
  if [ -z "$installer" ] || [ ! -f "$installer" ]; then
    mm_die "upgrade: installer not found (use ./install/install.sh --upgrade from a verified checkout)"
  fi
  if [ -z "${MEMOVAULT_SOURCE:-}" ] && [ ! -e "$MM_SOURCE/.git" ]; then
    export MEMOVAULT_SOURCE="$MM_SOURCE"
  fi
  exec bash "$installer" --upgrade "$@"
}

mm_usage() {
  cat <<'USAGE'
memovault - sink knowledge into the local memo vault.

Resolve:
  preflight                     show runtime (shell/fs), vault, search backend
  doctor                        check local vault access and search without writes
  version | --version           print installed VERSION (offline)
  check-update                  check the latest stable GitHub Release and tag
  upgrade [--version X.Y.Z] [--dry-run] [--force]
                                install a stable release, preserving configuration
  upgrade --no-pull             use local sources without networking

Capture / edit:
  new <domain> <title> [--tags a,b] [--kind atom] [--body "text"]
  append <note> "<markdown>"
  prepend <note> "<markdown>"   (inserted after frontmatter)
  read [--json] <note> [--trace T.A]
  distill <raw> <domain> <title> [--kind atom|scenario]
  supersede <old> <new>         mark old superseded by new
  daily                         (legacy) show today's daily note
  daily:append "<line>"         (legacy) append to today's daily note

Retrieve:
  --json immediately after read, search or recall emits untrusted JSON Lines.
  search [--json] <query> [--limit N] [--domain D] [--kind K] [--heat H]
                 [--include-raw] [--include-snippet] [--include-superseded]
  snip new "<desc>" --command "..." [--tags a,b]
  snip list [--tag t] [--limit N]
  snip search "<query>" [--tag t] [--limit N]
  snip get "<desc>" [--set name=value]
  snip rm "<desc>" --yes
  explore <note> --hops 2 --explain       inspect paths without logging (JSON lines)
  related --json <note> [--limit 1..5]     inspect unlinked candidates
  related --json --draft [--limit 1..5]    read up to 16384 UTF-8 bytes from stdin
                                read-only suggestions, verify before linking
  recall [--json [--explain]] <query> [--agent NAME] [--limit N] [--no-graph] [--include-superseded] [--trace T.A]
                                flags may precede <query>
  Add --paired with --trace for a private graph-off comparison at the same K.
  Omit --paired to stop. Keep .memovault/ledger.log private.
  cite <ref> [--trace T.A]      record use, optionally tied to a recall
  Trace IDs use a fresh task T and an attempt A (ASCII letters, digits, _ or -).
  Reuse T.A with a returned path for read or cite. Each new recall needs a new A.
  feedback <title> +1|-1        explicit reinforce signal (ledger only)
  dedupe <query-or-title>       near-duplicate candidates
  suggest                       promote/dedupe suggestions (no mutations)
  tags                          all tags with counts
  tag <name> | by-tag <name>    notes bearing a tag
  by-heat                       notes grouped by heat tier
  health | stats                vault inventory + efficacy (L0-L2 proxies)
  misses [--limit N]            local query details (sensitive, default 10)
  For an explicit follow-up, add --trace T.B --after-miss T.A to recall,
  search, new or append. Both IDs must share a task and differ in attempt.
  ledger:rotate [--keep N]      trim ledger.log (default keep 5000 lines)
  observe [--reuse] [--compare previous] [--group-by agent|origin] [--json]
                                read ledger windows without a snapshot
                                --reuse separates paired citations from exposures
  bench --size 100|500|1000     measure isolated CLI recalls
  eval [--fixture dir] [--limit N] [--no-graph|--compare-graph]
                                recall hit@k gate on fixture cases

Graph:
  backlinks [--json --explain] <note>  notes linking to this note
  links [--json --explain] <note>      notes this note links to
  --explain includes untrusted author evidence. Backlinks keep the original direction.
  orphans                       notes with no incoming links
  unresolved                    missing local references

Organize / curate:
  move <note> <folder-or-path>  preserve local Markdown and Wiki links
  rename <note> "<New Title>"  update title and supported local links
  On a recovery warning, stop writers and inspect the reported vault-local
  manifest and snapshots before restoring files. See SKILL.md.
  promote <note>                seedling -> growing -> evergreen
  moc <domain>                  (re)generate the domain index note

Vault path is $AGENT_MEMO_VAULT (default ~/.agent-memo-vault).
USAGE
}

# --- dispatch -------------------------------------------------------------

main() {
  local sub="${1:-}"
  [ -n "$sub" ] || { mm_usage; exit 0; }
  shift

  local MM_JSON=0 MM_EXPLAIN=0
  case "$sub" in
    read|search|recall|links|backlinks)
      if [ "${1:-}" = --json ]; then MM_JSON=1; shift; fi ;;
  esac
  case "$sub" in
    links|backlinks)
      if [ "$MM_JSON" = 1 ] && [ "${1:-}" = --explain ]; then
        MM_EXPLAIN=1; shift
      elif [ "$MM_JSON" = 1 ]; then
        mm_die "$sub: --json requires --explain"
      fi
      [ "$#" = 1 ] && [[ "$1" != --* ]] || mm_die "usage: $sub [--json --explain] <note>" ;;
  esac
  case "$sub" in
    version|--version|check-update|upgrade|preflight|doctor|help|-h|--help|eval|observe|bench) ;;
    links|backlinks|orphans|unresolved|health|stats|suggest)
      mm_path_start "$sub"
      mm_rel_prepare ;;
    *) mm_path_start "$sub" ;;
  esac

  case "$sub" in
    version|--version)
      [ "$#" = 0 ] || mm_die "usage: version"
      mm_version ;;
    check-update)
      [ "$#" = 0 ] || mm_die "usage: check-update"
      mm_release_target "$(mm_version)" "" ;;
    preflight)    mm_preflight ;;
    doctor)       mm_doctor "$@" ;;
    upgrade)      mm_cmd_upgrade "$@" ;;
    new)          mm_cmd_new "$@" ;;
    append)       mm_cmd_append "$@" ;;
    prepend)      mmfs_prepend "${1:-}" "${2:-}" ;;
    read)         mm_cmd_access read "$@" ;;
    distill)      mmfs_distill "$@" ;;
    supersede)    mmfs_supersede "${1:-}" "${2:-}" ;;
    daily)        mmfs_daily ;;
    daily:append) mmfs_daily_append "${1:-}" ;;
    search)       MM_SEARCH_OBS=1 mmfs_search "$@" ;;
    snip|snippet) mm_snip_main "$@" ;;
    explore)      mm_explore "$@" ;;
    related)      . "$MM_ROOT/lib/related.sh" && mm_related "$@" ;;
    recall)       mmfs_recall "$@" ;;
    cite)         mm_cmd_access cite "$@" ;;
    feedback)     mm_obs_feedback "${1:-}" "${2:-}" ;;
    dedupe)       mmfs_dedupe "$@" ;;
    suggest)      mm_obs_suggest ;;
    health|stats) mm_obs_health ;;
    misses)       mm_obs_misses "$@" ;;
    ledger:rotate) mm_obs_rotate "$@" ;;
    observe)      . "$MM_ROOT/lib/observe.sh" && mm_observe "$@" ;;
    bench)        . "$MM_ROOT/lib/bench.sh" && mm_bench "$@" ;;
    eval)         mm_eval_run "$@" ;;
    tags)         mmfs_tags ;;
    tag)          mmfs_tag "${1:-}" ;;
    by-tag)       mmfs_tag "${1:-}" ;;
    backlinks)    mmfs_backlinks "${1:-}" ;;
    links)        mmfs_links "${1:-}" ;;
    orphans)      mmfs_orphans ;;
    unresolved)   mmfs_unresolved ;;
    move)         mmfs_move "${1:-}" "${2:-}" ;;
    rename)       mmfs_rename "${1:-}" "${2:-}" ;;
    promote)      mm_promote "${1:-}" ;;
    moc)          mm_moc "${1:-}" ;;
    by-heat)      mm_by_heat ;;
    -h|--help|help) mm_usage ;;
    *)            mm_die "unknown subcommand: $sub (try: memovault help)" ;;
  esac
}

main "$@"