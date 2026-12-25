#!/usr/bin/env bash
# install/install.sh - install MemoVault into the canonical source location and
# inject pointer stubs into one or more coding agents.
# Requires a complete local checkout or installed skill. Bash 3.2 compatible.

set -uo pipefail

mm_die() { printf 'install: %s\n' "$*" >&2; exit 1; }
mm_log() { printf 'install: %s\n' "$*" >&2; }
mm_note() { printf '%s\n' "$*"; }

# Select the isolated read-only parser before help, option values or any
# installer action can consume the flag. Never expose local diagnostics.
CHECK_PROTOCOL=0
for arg in "$@"; do
  case "$arg" in
    --check-protocol|--check-protocol=*|--source-spelling|--source-spelling=*)
      CHECK_PROTOCOL=1; exec 2>/dev/null; break ;;
  esac
done

mm_protocol_error() {
  printf 'status=unavailable reason=%s next=inspect runtime=unverified\n' "$1"
  exit 2
}

# True if $1 looks like a complete MemoVault-SKILL checkout.
mm_is_full_tree() {
  local r="${1:-}"
  [ -n "$r" ] \
    && [ -f "$r/VERSION" ] \
    && [ -f "$r/SKILL.md" ] \
    && [ -f "$r/install/targets.sh" ] \
    && [ -f "$r/scripts/memovault.sh" ]
}

# Resolve the checkout or installed tree from the file on disk.
HERE=""
ROOT=""
_mm_src="${BASH_SOURCE[0]:-}"
if [ -n "$_mm_src" ] && [ -f "$_mm_src" ]; then
  HERE="$(cd "$(dirname "$_mm_src")" && pwd)" || HERE=""
  if [ -n "$HERE" ]; then
    ROOT="$(cd "$HERE/.." && pwd)" || ROOT=""
  fi
fi
unset _mm_src

# Only the executing installer supplies code. A truncated module can still
# source successfully, and a function inherited from the caller is no proof.
mm_load_checker_module() {
  local file="$HERE/$1" fn
  shift
  [ -f "$file" ] && [ ! -L "$file" ] && [ -r "$file" ] && [ -s "$file" ] ||
    mm_protocol_error catalog_invalid
  unset -f "$@" || mm_protocol_error catalog_invalid
  # The modules only define functions. A truncation just before () leaves
  # a bare command, so disable external lookup for this load only.
  local PATH=/dev/null || mm_protocol_error catalog_invalid
  . "$file" >/dev/null || mm_protocol_error catalog_invalid
  for fn in "$@"; do
    declare -F "$fn" >/dev/null || mm_protocol_error catalog_invalid
  done
}

if [ "$CHECK_PROTOCOL" = 1 ]; then
  [ -n "$ROOT" ] && [ -n "${HOME:-}" ] || mm_protocol_error source_unavailable
  [ -d "$HERE/lib" ] && [ ! -L "$HERE/lib" ] || mm_protocol_error catalog_invalid
  mm_load_checker_module targets.sh mm_target_list mm_target_path mm_target_kind mm_target_adapter
  mm_load_checker_module lib/resolve.sh mm_version_of mm_valid_version mm_read_env_vault_default
  mm_load_checker_module lib/catalog.sh mm_protocol_catalog
  mm_load_checker_module lib/protocol.sh mm_protocol_args mm_protocol_path mm_protocol_reference \
    mm_protocol_source mm_protocol_result mm_protocol_one mm_check_protocol
else
  mm_is_full_tree "$ROOT" || mm_die "use a verified checkout or a pinned skills.sh installation"
  . "$HERE/targets.sh"
  # shellcheck source=lib/resolve.sh
  . "$HERE/lib/resolve.sh"
fi

SOURCE="${MEMOVAULT_SOURCE:-$HOME/.agents/skills/memovault}"
# Stable vault target: never bake ambient AGENT_MEMO_VAULT into env.sh on
# upgrade. CLI --vault wins; else existing env.sh default; else home default.
VAULT="$HOME/.agent-memo-vault"
VAULT_CLI=0
RESET_ENV=0
HELPER="$SOURCE/scripts/memovault.sh"

DRY_RUN=0
FORCE=0
INLINE=0
STDOUT_MODE=0
FORCE_FS=0
DO_REGISTER=0
DO_SOURCE_ONLY=0
DO_VERIFY=0
DO_UPGRADE=0
REFRESH_PROTOCOL=0
AGENTS=""

mm_usage() {
  cat <<'USAGE'
install.sh - install MemoVault and inject it into agents.

Usage:
  install.sh [--source <dir>] [--vault <dir>] [--force] [--dry-run]
             [--source-only] [--register-vault] [--inline] [--verify]
             [--upgrade [--version X.Y.Z]]
             [--agent <name> ... | --all]
  install.sh --check-protocol [--source <dir>] [--source-spelling <dir>]
             [--agent <name> | --all]

  With no flags, defaults to --all (install source + inject every supported
  agent). Run from a verified checkout or installed tree.

Options:
  --source <dir>     skill source dir (default ~/.agents/skills/memovault)
  --vault <dir>      knowledge vault dir (default ~/.agent-memo-vault)
  --source-only      only install the source + scaffold the vault
  --register-vault   optional: register the vault in Obsidian's obsidian.json
                     so you can browse it in the desktop app (not required for
                     the helper)
  --agent <name>     inject into one agent (repeatable)
  --all              inject into every supported agent (default when no flags)
  --refresh-protocol update one existing managed agents block only
                     (use --agent <name> and preview with --dry-run)
  --inline           embed the full SKILL.md for Claude only
  --force            overwrite existing stubs, reinstall, or allow a pinned downgrade
  --force-fs         deprecated: ignored (runtime is always shell). Kept for
                     backward-compatible install scripts; prints a warning.
  --dry-run          print actions without writing
  --stdout           print the rendered body for an agent (for UI-only targets
                     such as Trae global AI Rules); requires --agent <name>
  --verify           check source, vault and injection structure only
                     (no writes). Optional --agent to limit which agents to check;
                     default checks every supported agent. Exit 1 if any check fails.
  --check-protocol   compare installed protocols offline (all by default)
                     Exit 0 for current, inline_current or native, 1 for
                     stale, drift, missing or invalid, 2 for errors.
                     Static results never verify client loading.
                     Preview stale managed blocks with --refresh-protocol
                     --agent NAME --dry-run, standalone files with
                     --stdout --agent NAME. Review drift manually.
  --source-spelling <dir>
                     with --check-protocol only, try an original absolute
                     spelling of the same source directory to explain drift.
                     A match still requires review (exit 1).
  --upgrade          install the latest stable GitHub Release, keeping configuration
  --version X.Y.Z    select a published release with --upgrade
  --no-pull          offline mode using complete local trees (also MEMOVAULT_DEV_REPO)
  --reset-env        rewrite env.sh (default vault ~/.agent-memo-vault, or --vault)
  -h | --help        show this help

Supported agents: claude, pi, codex, opencode, crush, gemini, cline, cursor,
trae, copilot.

Note: discovering ~/.agents/skills/memovault is not the same as always-on
memory. Cursor/Claude/etc. need their adapter injection (see --verify).
USAGE
}

# --- vault / env helpers ---------------------------------------------------

# Set VAULT for this run without using ambient AGENT_MEMO_VAULT pollution.
# Call after arg parse. Uses: --vault | existing env.sh | $HOME/.agent-memo-vault
mm_resolve_stable_vault() {
  local from_env
  if [ "$VAULT_CLI" = 1 ]; then
    return 0
  fi
  if [ "$RESET_ENV" = 1 ]; then
    VAULT="$HOME/.agent-memo-vault"
    return 0
  fi
  from_env="$(mm_read_env_vault_default "$SOURCE/env.sh")"
  if [ -n "$from_env" ]; then
    VAULT="$from_env"
    return 0
  fi
  VAULT="$HOME/.agent-memo-vault"
}

# --- actions ---------------------------------------------------------------

mm_install_source() {
  mm_note "1) install skill source -> $SOURCE"
  if [ "$DRY_RUN" = 1 ]; then return 0; fi
  # Equivalent spellings (for example a parent segment in HOME) must
  # never send an in-place installation through directory replacement.
  if [ "$ROOT" -ef "$SOURCE" ]; then
    mm_note "   ROOT equals SOURCE; skip copy (already in place)"
    chmod +x "$SOURCE/scripts/memovault.sh" 2>/dev/null || true
    chmod +x "$SOURCE/install/install.sh" 2>/dev/null || true
    printf '%s\n' "$ROOT" > "$SOURCE/.source-origin" 2>/dev/null || true
    return 0
  fi
  mkdir -p "$SOURCE"
  local item
  for item in SKILL.md AGENTS.md CLAUDE.md README.md VERSION scripts templates docs install; do
    [ -e "$ROOT/$item" ] || continue
    if [ -d "$ROOT/$item" ]; then
      rm -rf "$SOURCE/$item"
      cp -R "$ROOT/$item" "$SOURCE/$item"
    else
      cp "$ROOT/$item" "$SOURCE/$item"
    fi
  done
  chmod +x "$SOURCE/scripts/memovault.sh" 2>/dev/null || true
  chmod +x "$SOURCE/install/install.sh" 2>/dev/null || true
  # Record where the source was copied from, so `upgrade` can auto-detect the
  # tree and compare versions. Overridden by MEMOVAULT_DEV_REPO.
  printf '%s\n' "$ROOT" > "$SOURCE/.source-origin" 2>/dev/null || true
}

mm_scaffold_vault() {
  mm_note "2) scaffold vault -> $VAULT"
  if [ "$DRY_RUN" = 1 ]; then return 0; fi
  mkdir -p "$VAULT/brain" "$VAULT/daily" "$VAULT/templates"
  local t
  for t in note daily moc skill; do
    [ -f "$VAULT/templates/$t.md" ] || cp "$ROOT/templates/$t.md" "$VAULT/templates/$t.md" 2>/dev/null || true
  done
}

# Write env.sh. Preserves existing file unless --vault, --reset-env, or missing.
mm_write_env() {
  if [ -f "$SOURCE/env.sh" ] && [ "$VAULT_CLI" = 0 ] && [ "$RESET_ENV" = 0 ]; then
    mm_note "3) keep env snippet -> $SOURCE/env.sh (use --vault / --reset-env to rewrite)"
    return 0
  fi
  mm_note "3) write env snippet -> $SOURCE/env.sh"
  if [ "$DRY_RUN" = 1 ]; then return 0; fi
  cat > "$SOURCE/env.sh" <<EOF
# Runtime config for the MemoVault helper. The helper sources this file at
# startup, so it applies to every caller (agents rarely export env vars
# themselves). Each var uses \${VAR:-...} so a caller may override per call.
export AGENT_MEMO_VAULT="\${AGENT_MEMO_VAULT:-$VAULT}"
EOF
  if [ "$FORCE_FS" = 1 ]; then
    cat >> "$SOURCE/env.sh" <<'EOF'
# MM_FORCE_FS is deprecated and ignored (runtime is always shell).
EOF
  fi
}

# Render an adapter template with placeholders substituted. Print to stdout.
mm_render() {
  local adapter="$1"
  [ -f "$ROOT/install/adapters/$adapter" ] || mm_die "adapter not found: $adapter"
  MV_SOURCE="$SOURCE" MV_HELPER="$HELPER" MV_VAULT="$VAULT" awk '
    {
      line=$0
      while (match(line,/__MEMOVAULT_(SOURCE|HELPER|VAULT)__/)) {
        name=substr(line,RSTART,RLENGTH)
        sub(/^__MEMOVAULT_/, "", name)
        sub(/__$/, "", name)
        printf "%s%s", substr(line,1,RSTART-1), ENVIRON["MV_"name]
        line=substr(line,RSTART+RLENGTH)
      }
      print line
    }
  ' "$ROOT/install/adapters/$adapter"
}

# Compose the final injected body: the agent header plus the shared memory
# protocol (auto recall, semi-auto capture). Authored once in _protocol.md.
mm_compose() {
  local adapter="$1"
  mm_render "$adapter" || return 1
  printf '\n'
  mm_render "${2:-_protocol.md}"
}

mm_inject_one() {
  local agent="$1"
  local kind path adapter
  kind="$(mm_target_kind "$agent")" || mm_die "unknown agent: $agent"
  path="$(mm_target_path "$agent")"
  adapter="$(mm_target_adapter "$agent")"
  mm_note "*) inject [$kind] $agent -> $path"

  if [ "$DRY_RUN" = 1 ]; then
    if [ "$INLINE" = 1 ] && [ "$kind" = skill ]; then
      mm_note "   (inline mode: would embed full SKILL.md)"
    else
      mm_compose "$adapter" | sed 's/^/   | /'
    fi
    return 0
  fi

  if [ "$kind" = native ]; then
    mm_note "   native: self-contained skill auto-discovered at $SOURCE"
    return 0
  fi

  mkdir -p "$(dirname "$path")"

  if [ "$kind" = skill ]; then
    if [ "$INLINE" = 1 ]; then
      [ -f "$path" ] && [ "$FORCE" = 0 ] && mm_die "exists (use --force): $path"
      cp "$ROOT/SKILL.md" "$path"
    else
      [ -f "$path" ] && [ "$FORCE" = 0 ] && mm_die "exists (use --force): $path"
      mm_compose "$adapter" > "$path"
    fi
    return 0
  fi

  if [ "$kind" = rules ]; then
    [ -f "$path" ] && [ "$FORCE" = 0 ] && mm_die "exists (use --force): $path"
    mm_compose "$adapter" > "$path"
    return 0
  fi

  # kind = agents: append an idempotent block to an AGENTS.md style file.
  if [ -f "$path" ] && grep -q '<!-- begin memovault -->' "$path" 2>/dev/null; then
    if [ "$FORCE" = 1 ]; then
      mm_remove_block "$path"
    else
      mm_note "   block already present in $path (use --force to refresh)"
      return 0
    fi
  fi
  {
    printf '\n<!-- begin memovault -->\n'
    mm_compose "$adapter"
    printf '<!-- end memovault -->\n'
  } >> "$path"
}

# Share exact marker rules with refresh. The diagnostic also reports
# damaged lookalikes and distinguishes a missing pair from a broken one.
mm_protocol_bounds() {
  LC_ALL=C awk -v strict="$2" '
    /^<!-- begin memovault -->$/ {b=NR; nb++; next}
    /^<!-- end memovault -->$/ {e=NR; ne++; next}
    strict && tolower($0) ~ /<!--[[:space:]]*(begin|end)[[:space:]]+memovault([[:space:]]|--|$)/ {bad=1}
    END {
      if (!bad && nb==1 && ne==1 && b<e) print b, e
      else if (!strict) exit 1
      else if (!bad && !nb && !ne) print "missing"
      else print "invalid"
    }
  ' "$1"
}

# Replace only the interior of one unambiguous existing managed block.
# The preview and replacement use the same staged bytes. No source sync,
# scaffolding or adapter discovery is performed by this operation.
mm_refresh_protocol() (
  [ "$DO_UPGRADE$DO_VERIFY$STDOUT_MODE$INLINE$DO_REGISTER$DO_SOURCE_ONLY$VAULT_CLI$RESET_ENV" = 00000000 ] ||
    mm_die "refresh the protocol separately"
  agent="${AGENTS# }"
  [ -n "$agent" ] && [ "$(mm_target_kind "$agent")" = agents ] ||
    mm_die "expected one --agent with an existing managed block"
  path="$(mm_target_path "$agent")" || exit 1
  adapter="$(mm_target_adapter "$agent")" || exit 1
  [ -f "$path" ] && [ ! -L "$path" ] || mm_die "expected a regular agent file"
  [ -x "$HELPER" ] && [ -f "$SOURCE/scripts/lib/output.awk" ] ||
    mm_die "install the JSON-capable helper first"
  bounds="$(mm_protocol_bounds "$path" 0)" || mm_die "missing, duplicate or unordered managed markers"
  umask 077
  tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/memovault-protocol.XXXXXX")" || exit 1
  trap 'rm -rf "$tmpdir"' EXIT
  cp -p "$path" "$tmpdir/original" || exit 1
  {
    head -n "${bounds% *}" "$tmpdir/original" &&
      mm_compose "$adapter" &&
      tail -n "+${bounds#* }" "$tmpdir/original"
  } > "$tmpdir/rendered" || mm_die "cannot render protocol"
  if cmp -s "$tmpdir/original" "$tmpdir/rendered"; then
    mm_note "protocol already current"
    exit 0
  fi
  if [ "$DRY_RUN" = 1 ]; then
    diff -u "$tmpdir/original" "$tmpdir/rendered"
    [ "$?" -eq 1 ]
    exit $?
  fi
  backup="$(mktemp "$path.memovault-backup.XXXXXX")" || exit 1
  cp -p "$tmpdir/original" "$backup" || exit 1
  mm_note "backup=$backup"
  staged="$(mktemp "$path.memovault-new.XXXXXX")" || exit 1
  cp -p "$backup" "$staged" && cat "$tmpdir/rendered" > "$staged" &&
    cmp -s "$path" "$backup" && mv "$staged" "$path" ||
    { rm -f "$staged"; mm_die "unable to safely update the managed block"; }
  mm_note "refreshed $agent protocol"
)

# Remove an existing memovault block from an AGENTS.md style file.
mm_remove_block() {
  local f="$1" tmp; tmp="$(mktemp)"
  awk '
    /<!-- begin memovault -->/ { skip = 1; next }
    /<!-- end memovault -->/ { skip = 0; next }
    !skip { print }
  ' "$f" > "$tmp" && mv "$tmp" "$f"
  return 0
}

# Locate obsidian.json across platforms. Print path or return 1.
mm_obsidian_json() {
  local f
  for f in \
    "$HOME/Library/Application Support/obsidian/obsidian.json" \
    "$HOME/.config/obsidian/obsidian.json"; do
    [ -f "$f" ] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

mm_register_vault() {
  mm_note "+) register vault into Obsidian"
  local f; f="$(mm_obsidian_json)" || { mm_note "   obsidian.json not found; register '$VAULT' manually in Obsidian (open folder as vault)."; return 0; }
  if grep -q "\"$VAULT\"" "$f" 2>/dev/null; then
    mm_note "   vault already registered: $VAULT"
    return 0
  fi
  command -v jq >/dev/null 2>&1 || { mm_note "   jq not installed; add this entry manually to $f:\n   \"<id>\": {\"path\":\"$VAULT\",\"open\":false}"; return 0; }
  local id ts tmp
  id="$(openssl rand -hex 8 2>/dev/null || printf '%016x' "$(date +%s)$$")"
  ts="$(python3 -c 'import time;print(int(time.time()*1000))' 2>/dev/null || printf '%s000' "$(date +%s)")"
  if [ "$DRY_RUN" = 1 ]; then
    mm_note "   would add vault id=$id path=$VAULT to $f"
    return 0
  fi
  cp "$f" "$f.bak.$(date +%Y%m%d%H%M%S)"
  tmp="$(mktemp)"
  jq --arg id "$id" --arg path "$VAULT" --argjson ts "$ts" \
    '.vaults[$id] = {path:$path, ts:$ts, open:false}' "$f" > "$tmp" \
    && mv "$tmp" "$f" || { rm -f "$tmp"; mm_die "failed to update $f (backup kept)"; }
  mm_note "   registered vault id=$id path=$VAULT"
  mm_note "   requires Obsidian 1.12.7+ and the app restarted to take effect"
}

# Return 0 if file $1 contains fixed string $2.
mm_file_has() {
  local f="$1" needle="$2"
  [ -f "$f" ] && grep -qF "$needle" "$f" 2>/dev/null
}

# Print one verify line: status agent detail
mm_verify_line() {
  local status="$1" agent="$2" detail="$3"
  printf '%-4s %-10s %s\n' "$status" "$agent" "$detail"
}

# Check one agent's always-on injection. Echo status line; return 0 if ok.
mm_verify_agent() {
  local agent="$1"
  local kind path
  kind="$(mm_target_kind "$agent")" || { mm_verify_line FAIL "$agent" "unknown agent"; return 1; }
  path="$(mm_target_path "$agent")"

  if [ "$kind" = native ]; then
    if [ -f "$SOURCE/SKILL.md" ] && [ -x "$HELPER" ] && mm_file_has "$SOURCE/SKILL.md" "Memory protocol"; then
      mm_verify_line OK "$agent" "native -> $SOURCE (auto-discovered; not always-on by itself)"
      return 0
    fi
    mm_verify_line FAIL "$agent" "native source incomplete at $SOURCE"
    return 1
  fi

  if [ ! -f "$path" ]; then
    mm_verify_line FAIL "$agent" "missing $path (run: install.sh --agent $agent)"
    return 1
  fi

  if [ "$kind" = agents ]; then
    if ! mm_file_has "$path" "<!-- begin memovault -->"; then
      mm_verify_line FAIL "$agent" "no memovault block in $path"
      return 1
    fi
  fi

  if ! mm_file_has "$path" "Memory protocol"; then
    mm_verify_line FAIL "$agent" "injected but missing Memory protocol in $path (re-run with --force)"
    return 1
  fi

  if [ "$agent" = cursor ] && ! mm_file_has "$path" "alwaysApply: true"; then
    mm_verify_line FAIL "$agent" "missing alwaysApply: true in $path"
    return 1
  fi

  mm_verify_line OK "$agent" "[$kind] $path"
  return 0
}

# Read-only health check: source, vault scaffold, always-on injections.
# Exit 1 if anything required is missing. Does not write.
mm_verify() {
  local agents="$1"
  local fail=0

  mm_note "verify source: $SOURCE"
  if [ ! -f "$SOURCE/SKILL.md" ]; then
    mm_verify_line FAIL source "missing $SOURCE/SKILL.md"
    fail=1
  elif ! mm_file_has "$SOURCE/SKILL.md" "Memory protocol"; then
    mm_verify_line FAIL source "SKILL.md present but missing Memory protocol section"
    fail=1
  else
    mm_verify_line OK source "$SOURCE/SKILL.md"
  fi

  if [ ! -x "$HELPER" ]; then
    mm_verify_line FAIL helper "missing or not executable: $HELPER"
    fail=1
  else
    mm_verify_line OK helper "$HELPER"
  fi

  mm_note "verify vault: $VAULT"
  if [ ! -d "$VAULT/brain" ]; then
    mm_verify_line FAIL vault "scaffold incomplete (need brain/ under $VAULT)"
    fail=1
  else
    mm_verify_line OK vault "$VAULT"
  fi

  mm_note "verify always-on injection (discovery alone is not enough):"
  local a
  for a in $agents; do
    mm_verify_agent "$a" || fail=1
  done

  mm_note ""
  if [ "$fail" -ne 0 ]; then
    mm_note "verify: FAIL (fix with: ./install/install.sh --all --force)"
    return 1
  fi
  mm_note "verify: OK"
  mm_note "next: $HELPER preflight"
  return 0
}

# Explicit developer and offline mode only.
mm_local_upgrade() {
  local dev
  export MM_RESOLVE_SOURCE="$SOURCE"
  export MM_RESOLVE_ROOT="$ROOT"
  dev="$(mm_pick_upgrade_tree)" \
    || mm_die "upgrade: cannot locate a full tree (set MEMOVAULT_DEV_REPO or run from a checkout / refresh cache)"

  local inst_ver dev_ver rel
  inst_ver="$(mm_version_of "$SOURCE")"
  dev_ver="$(mm_version_of "$dev")"
  mm_note "upgrade: installed=$inst_ver picked=$dev_ver"

  mm_valid_version "$dev_ver" || mm_die "invalid target VERSION"
  [ -z "$inst_ver" ] || mm_valid_version "$inst_ver" || mm_die "invalid installed VERSION"
  if [ -z "$inst_ver" ]; then
    mm_note "upgrade: installed has no VERSION; proceeding (first install)"
  else
    rel="$(mm_vercmp "$dev_ver" "$inst_ver")"
    case "$rel" in
      newer) mm_note "upgrade: update available ($inst_ver -> $dev_ver)" ;;
      equal)
        if [ "$FORCE" = 1 ]; then
          mm_note "upgrade: already at $inst_ver (forcing re-sync)"
        else
          mm_note "upgrade: already up to date ($inst_ver); use --force to re-sync anyway"
          return 0
        fi
        ;;
      older)
        if [ "$FORCE" = 1 ]; then
          mm_note "upgrade: picked ($dev_ver) is older than installed ($inst_ver); forcing downgrade"
        else
          mm_die "upgrade: picked ($dev_ver) is older than installed ($inst_ver); refuse without --force"
        fi
        ;;
    esac
  fi

  mm_validate_protocol_package "$dev" || mm_die "invalid protocol package"
  ROOT="$dev"
  HELPER="$SOURCE/scripts/memovault.sh"
  FORCE=1
  mm_resolve_stable_vault

  mm_install_source
  mm_scaffold_vault
  mm_write_env

  if [ -z "$AGENTS" ]; then
    AGENTS="$(mm_target_list | tr '\n' ' ')"
  fi
  local a
  for a in $AGENTS; do
    mm_inject_one "$a"
  done

  mm_note ""
  mm_note "upgrade: done ($inst_ver -> $dev_ver)"
  mm_note "next: $HELPER preflight"
}

# --- arg parsing -----------------------------------------------------------

if [ "$CHECK_PROTOCOL" = 1 ]; then
  mm_check_protocol "$@"
  exit $?
fi

NO_PULL=0
REQUESTED=""
while [ $# -gt 0 ]; do
  case "$1" in
    --source) SOURCE="$2"; shift 2 ;;
    --vault) VAULT="$2"; VAULT_CLI=1; shift 2 ;;
    --agent) AGENTS="$AGENTS $2"; shift 2 ;;
    --all) AGENTS="$(mm_target_list | tr '\n' ' ')"; shift ;;
    --source-only) DO_SOURCE_ONLY=1; shift ;;
    --register-vault) DO_REGISTER=1; shift ;;
    --inline) INLINE=1; shift ;;
    --force) FORCE=1; shift ;;
    --force-fs)
      FORCE_FS=1
      printf 'install: --force-fs is deprecated and ignored (runtime is always shell)\n' >&2
      shift
      ;;
    --dry-run) DRY_RUN=1; shift ;;
    --stdout) STDOUT_MODE=1; shift ;;
    --verify) DO_VERIFY=1; shift ;;
    --upgrade) DO_UPGRADE=1; shift ;;
    --refresh-protocol) REFRESH_PROTOCOL=1; shift ;;
    --version)
      [ "$#" -ge 2 ] && [ -z "$REQUESTED" ] && mm_valid_version "${2#v}" ||
        mm_die "expected a single --version X.Y.Z"
      REQUESTED="${2#v}"; shift 2 ;;
    --no-pull) NO_PULL=1; shift ;;
    --reset-env) RESET_ENV=1; shift ;;
    -h|--help) mm_usage; exit 0 ;;
    *) mm_die "unknown flag: $1 (try --help)" ;;
  esac
done

[ -z "$REQUESTED" ] || [ "$DO_UPGRADE" = 1 ] || mm_die "--version requires --upgrade"
HELPER="$SOURCE/scripts/memovault.sh"
mm_resolve_stable_vault

if [ "$REFRESH_PROTOCOL" = 1 ]; then
  mm_refresh_protocol
  exit $?
fi

# Render-only mode: print the composed body for an agent and exit. Used for
# UI-only targets (e.g. Trae global AI Rules) where there is no file to write.
if [ "$STDOUT_MODE" = 1 ]; then
  [ -n "$AGENTS" ] || mm_die "--stdout requires --agent <name>"
  for a in $AGENTS; do
    mm_target_kind "$a" >/dev/null || mm_die "unknown agent: $a"
    mm_compose "$(mm_target_adapter "$a")"
    printf '\n--- (end of %s) ---\n\n' "$a"
  done
  exit 0
fi

# Read-only verify: does not install or inject.
if [ "$DO_VERIFY" = 1 ]; then
  if [ -z "$AGENTS" ]; then
    AGENTS="$(mm_target_list | tr '\n' ' ')"
  fi
  mm_verify "$AGENTS"
  exit $?
fi

# Offline development is explicit. Release upgrades keep the current adapters.
if [ "$DO_UPGRADE" = 1 ]; then
  . "$HERE/lib/catalog.sh" || exit 1
  if [ "$NO_PULL" = 1 ] || [ -n "${MEMOVAULT_DEV_REPO:-}" ]; then
    [ -z "$REQUESTED" ] || mm_die "release pins cannot be mixed with a local source"
    mm_local_upgrade
  else
    . "$HERE/lib/release.sh" || exit 1
    . "$HERE/lib/upgrade.sh" || exit 1
    mm_release_upgrade
  fi
  exit $?
fi

if [ -z "$AGENTS" ] && [ "$DO_SOURCE_ONLY" = 0 ] && [ "$DO_REGISTER" = 0 ]; then
  # Preserve the native installer default.
  AGENTS="$(mm_target_list | tr '\n' ' ')"
fi

# always ensure source + vault + env for any real action
mm_install_source
mm_scaffold_vault
mm_write_env

[ "$DO_REGISTER" = 1 ] && mm_register_vault

if [ -n "$AGENTS" ]; then
  for a in $AGENTS; do
    mm_inject_one "$a"
  done
fi

mm_note ""
mm_note "done."
mm_note "next steps:"
mm_note "  - restart your terminal and your agent(s) so the new skill/rules load"
mm_note "  - verify injection: $ROOT/install/install.sh --verify"
mm_note "  - verify helper: $HELPER preflight"
mm_note "  - Obsidian desktop is optional (browse only); use --register-vault if desired"
