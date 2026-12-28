#!/usr/bin/env bash
# Sourced by run.sh. Only the disposable installer renders historical bodies.

protocol_check() {
  local want="$1" label="$2" rc=0 log="$E2E_ROOT/protocol"
  shift 2
  "$installer" "$@" > "$log.out" 2> "$log.err" || rc=$?
  rows="$(cat "$log.out")"
  assert_eq "$want" "$rc" "protocol $label exit"
  if [ -s "$log.err" ] || ! printf '%s\n' "$rows" | cmp -s - "$log.out"; then
    e2e_fail "protocol $label" "unexpected stderr or line termination"
  fi
  case "$rows" in
    *"$root"*|*PrivateFixture*|*PrivateText*|*'## Memory protocol'*)
      e2e_fail "protocol $label" "private data in diagnostics"
      rows="" ;;
  esac
}

protocol_global_error() {
  local reason="$1"
  shift
  protocol_check 2 "$reason" "$@"
  assert_eq "status=unavailable reason=$reason next=inspect runtime=unverified" "$rows" "protocol $reason"
}

# Start from the checked ten exact records. Only the adapter evidence may
# differ, including on a mix of current and historical templates.
protocol_spelling_pair() {
  local original="$1" active="$2" exact="$3" code="$4" explained
  explained="$(printf '%s\n' "$exact" | sed -E '
    s/detected=r5 status=current reason=exact next=none/detected=unknown status=drift reason=source_spelling_current next=review/
    s/detected=r[1234] status=stale reason=historical next=preview_[a-z]+/detected=unknown status=drift reason=source_spelling_historical next=review/
  ')"
  protocol_check 1 "changed source" --check-protocol --source "$active"
  assert_eq "$(printf '%s\n' "$explained" | sed -E 's/source_spelling_[a-z]+/unrecognized/')" "$rows" "protocol default drift"
  protocol_check 1 "alternate rendering" --source-spelling "$original" --all --check-protocol --source "$active"
  assert_eq "$explained" "$rows" "protocol spelling explains only exact alternative bytes"
  protocol_check "$code" "original rendering" --check-protocol --source "$original" --source-spelling "$active"
  assert_eq "$exact" "$rows" "protocol original rendering takes precedence"
}

protocol_spelling_suite() {
  local fresh="$1" segment before
  local -x PROTOCOL_CMP PROTOCOL_TARGET="$cursor"
  PROTOCOL_CMP="$(command -v cmp)"
  cat > "$root/bin/cmp" <<'CMP'
#!/usr/bin/env bash
# Only fail when comparing the matching (alternate) Cursor bytes.
"$PROTOCOL_CMP" "$@" || exit $?
if [ "${3:-}" = "$PROTOCOL_TARGET" ]; then exit 3; fi
CMP
  chmod +x "$root/bin/cmp"
  before="$(protocol_snapshot)"
  protocol_spelling_pair "$src" "$canonical" "$fresh" 0
  protocol_check 0 "same spelling" --check-protocol --source-spelling "$src"
  assert_eq "$fresh" "$rows" "protocol unchanged spelling is inert"
  protocol_check 0 "dot segments" --check-protocol --source-spelling "$canonical//./" --agent cursor
  protocol_global_error invalid_arguments --source-spelling "$src" --all
  protocol_global_error invalid_arguments --check-protocol --source-spelling
  protocol_global_error invalid_arguments --check-protocol --source-spelling ''
  protocol_global_error invalid_arguments --check-protocol --source-spelling relative
  protocol_global_error invalid_arguments --check-protocol --source-spelling="$src"
  protocol_global_error invalid_arguments --check-protocol --source-spelling "$src" --source-spelling "$src"
  protocol_global_error invalid_arguments --check-protocol --source-spelling "$src" --upgrade
  protocol_global_error source_unavailable --check-protocol --source "$root/missing" --source-spelling "$src"
  for segment in link missing bin/awk; do
    protocol_global_error spelling_unavailable --check-protocol --source-spelling "$root/$segment/../${src#"$root/tmp/../"}"
  done

  set -- --check-protocol --agent cursor --source "$canonical" --source-spelling "$src"
  PATH="$root/bin:$PATH" FAIL_RENDER="$src" protocol_check 2 "alternate render failure" "$@"
  assert_contains "$rows" 'status=unavailable reason=render_failed' "protocol alternate render failure"
  PATH="$root/bin:$PATH" protocol_check 2 "alternate comparison failure" "$@"
  assert_contains "$rows" 'status=unavailable reason=comparison_failed' "protocol alternate comparison failure"
  assert_eq "$before" "$(protocol_snapshot)" "protocol spelling checks are read-only"
  if [ "$(id -u)" != 0 ]; then
    mkdir "$root/blocked" && chmod 000 "$root/blocked"
    protocol_global_error spelling_unavailable --check-protocol --source-spelling "$root/blocked/../${src#"$root/tmp/../"}"
    chmod 700 "$root/blocked"
  fi
  mv "$src/env.sh" "$root/stored"
  protocol_check 1 "different vault default" "$@"
  assert_contains "$rows" 'status=drift reason=unrecognized' "protocol spelling keeps the vault default"
  mv "$root/stored" "$src/env.sh"

  # Reinstall with the other spelling before the historical fixtures replace it.
  "$installer" --force --source "$canonical" --all >/dev/null || { e2e_fail "protocol reverse install"; return; }
  protocol_spelling_pair "$canonical" "$src" "$fresh" 0
}

protocol_row() {
  printf 'agent=%s kind=%s skill_version=%s expected=%s detected=%s status=%s reason=%s next=%s runtime=unverified\n' \
    "$1" "$2" "$version" "$3" "$4" "$5" "$6" "$7"
}

protocol_snapshot() {
  {
    find "$root" -print
    find "$HOME" -exec ls -ld {} +
    find "$root" -type f -exec cksum {} +
  } | LC_ALL=C sort | cksum
}

# Compare raw streams outside the snapshot. Command substitution strips final LFs.
protocol_startup_failure() {
  local mode rc
  for mode in single default all; do
    rm -f "$io/called"
    case "$mode" in
      single)  set -- --agent codex ;;
      default) set -- ;;
      all)     set -- --all ;;
    esac
    rc=0
    "$checker/install/install.sh" --check-protocol --source "$src" "$@" \
      > "$io/out" 2> "$io/err" || rc=$?
    if [ "$rc" = 2 ] && cmp -s "$io/expected" "$io/out" && [ ! -s "$io/err" ] && [ ! -e "$io/called" ]; then
      e2e_pass "protocol startup $module $fault $mode"
    else
      e2e_fail "protocol startup $module $fault $mode" "exit=$rc or unexpected output or substitute call"
    fi
  done
}

protocol_startup_suite() {
  local checker="$E2E_ROOT/checker" io="$E2E_ROOT/streams" module file original fault name before
  mkdir "$io" && cp -R "$src" "$checker" || { e2e_fail "protocol checker fixture"; return; }
  local -x PROBE="$io/called"
  printf '%s\n' 'status=unavailable reason=catalog_invalid next=inspect runtime=unverified' > "$io/expected"
  before="$(protocol_snapshot)"
  for module in targets.sh lib/resolve.sh lib/catalog.sh lib/protocol.sh; do
    file="$checker/install/$module"
    original="$src/install/$module"
    rm "$file"
    fault=missing protocol_startup_failure
    mkdir "$file"
    fault=directory protocol_startup_failure
    rmdir "$file"
    ln -s "$original" "$file"
    fault=link protocol_startup_failure
    rm "$file" || { e2e_fail "protocol remove fixture link"; return; }
    if [ "$(id -u)" != 0 ]; then
      cp "$original" "$file" && chmod 000 "$file"
      fault=unreadable protocol_startup_failure
      chmod 600 "$file"
    fi
    : > "$file"
    fault=empty protocol_startup_failure
    head -n 1 "$original" > "$file"
    fault=header protocol_startup_failure
    for fault in syntax failure noisy; do
      cp "$original" "$file"
      case "$fault" in
        syntax) printf '\nif true; then\n' ;;
        failure) printf '\nreturn 7\n' ;;
        noisy) printf '\necho PrivateText; echo PrivateText >&2; return 7\n' ;;
      esac >> "$file"
      protocol_startup_failure
    done
    case "$module" in
      targets.sh) set -- mm_target_list mm_target_path mm_target_kind mm_target_adapter ;;
      lib/resolve.sh) set -- mm_version_of mm_valid_version mm_read_env_vault_default ;;
      lib/catalog.sh) set -- mm_protocol_catalog ;;
      lib/protocol.sh) set -- mm_protocol_args mm_protocol_path mm_protocol_reference mm_protocol_source \
        mm_protocol_result mm_protocol_one mm_check_protocol ;;
    esac
    for name in "$@"; do
      sed "s/^$name()/disabled_$name()/" "$original" > "$file"
      fault="$name" protocol_startup_failure
      # A prefix ending right before () is also a valid command.
      sed "/^$name()/,\$d" "$original" > "$file"
      printf '%s' "$name" >> "$file"
      printf '%s\n' '#!/bin/sh' ': > "$PROBE"' > "$io/$name"
      chmod +x "$io/$name"
      PATH="$io:$PATH" fault="prefix-$name" protocol_startup_failure
    done
    cp "$original" "$file"
  done

  # Truncate just before the final entry. Neither a command on PATH nor a
  # function already defined at interpreter startup can fill in the blank.
  sed '/^mm_check_protocol()/,$d' "$original" > "$file"
  PATH="$io:$PATH" fault=command protocol_startup_failure
  printf '%s\n' 'mm_check_protocol() { : > "$PROBE"; }' > "$io/env"
  BASH_ENV="$io/env" fault=inherited protocol_startup_failure
  assert_eq "$before" "$(protocol_snapshot)" "protocol broken checker leaves inspected tree untouched"
}

# Exercise the release staging gate without resolving a tag or using a network.
protocol_release_gate() (
  . "$src/install/targets.sh"
  . "$src/install/lib/resolve.sh"
  . "$src/install/lib/catalog.sh"
  . "$src/install/lib/upgrade.sh"
  RELEASE_TAG="v$version"
  mm_validate_release_tree "$candidate"
)

protocol_suite() {
  local root="$E2E_ROOT/PrivateFixture" vault rows before version flag now rev damage
  local -x HOME="$root/tmp/../home 中文 # & test" TMPDIR="$root/tmp" AGENT_MEMO_VAULT="$root/ambient"
  local -x MEMOVAULT_SOURCE="$HOME/.agents/skills/memovault" MEMOVAULT_DEV_REPO="$root/missing"
  local src="$MEMOVAULT_SOURCE" codex="$HOME/.codex/AGENTS.md" candidate="$root/package"
  local canonical fresh
  local installer="$src/install/install.sh" adapters="$src/install/adapters"
  local claude="$HOME/.claude/skills/memovault/SKILL.md" cursor="$HOME/.cursor/rules/memovault.mdc"
  local begin='<!-- begin memovault -->' end='<!-- end memovault -->'
  vault="$root/PrivateFixture vault & files"
  mkdir -p "$TMPDIR" "$HOME"
  "$E2E_REPO/install/install.sh" --all --vault "$vault" >/dev/null ||
    { e2e_fail "protocol fixture install"; return; }
  version="$(cat "$src/VERSION")"
  now="$(cat "$codex")"
  protocol_check 0 "fresh install" --check-protocol --all
  assert_eq 8 "$(printf '%s\n' "$rows" | grep -c ' status=current ')" "protocol fresh adapters"
  fresh="$rows"
  canonical="$(cd "$src" && pwd -P)" || { e2e_fail "protocol resolve fixture"; return; }
  "$installer" --source-only >/dev/null || { e2e_fail "protocol self install"; return; }
  assert_file "$src/install/lib/protocol.sh" "same directory with parent segments retains installer"
  protocol_startup_suite

  # A failed reader may already have produced plausible output.
  mkdir -p "$root/bin"
  local -x PROTOCOL_AWK
  PROTOCOL_AWK="$(command -v awk)"
  cat > "$root/bin/awk" <<'AWK'
#!/usr/bin/env bash
if [ -n "${FAIL_RENDER:-}" ] && [ "${MV_SOURCE:-}" = "$FAIL_RENDER" ]; then exit 66; fi
if [ "$1" = -v ] && [ "$2" = a=codex ]; then
  "$PROTOCOL_AWK" "$@"
  exit 66
fi
exec "$PROTOCOL_AWK" "$@"
AWK
  chmod +x "$root/bin/awk"
  PATH="$root/bin:$PATH" protocol_check 2 "failed catalog read" --check-protocol --agent codex
  assert_contains "$rows" 'status=unavailable reason=catalog_read_failed' "protocol rejects partial read"
  ln -s "$TMPDIR" "$root/link"
  protocol_check 2 "link before parent segment" --check-protocol --source "$root/link/../home 中文 # & test/.agents/skills/memovault"
  assert_contains "$rows" 'reason=source_unavailable' "protocol does not collapse unsafe paths"
  protocol_spelling_suite "$fresh"

  # Render seven old files, retaining one current block with private outer text.
  for rev in r1 r2 r3 r4; do
    cp "$adapters/history/$rev.md" "$adapters/_protocol.md" ||
      { e2e_fail "protocol missing fixture $rev"; return; }
    case "$rev" in
      r1) set -- --all ;;
      r2) set -- --agent cline ;;
      r3) set -- --agent gemini ;;
      r4) set -- --agent crush ;;
    esac
    "$installer" --force "$@" >/dev/null || { e2e_fail "protocol render $rev"; return; }
  done
  cp "$E2E_REPO/install/adapters/_protocol.md" "$adapters/_protocol.md"
  printf 'PrivateText%s\nPrivateText' "$now" > "$codex"
  printf 'exit 91\n' >> "$src/env.sh"
  if rows="$("$installer" --verify)"; then
    assert_contains "$rows" "verify: OK" "verify still accepts old protocols"
  else
    e2e_fail "verify no longer accepts old protocols"
  fi
  mv "$vault" "$root/offline"
  before="$(protocol_snapshot)"
  protocol_check 1 "default all" --check-protocol
  assert_eq "$(
    protocol_row claude skill r5 r1 stale historical preview_stdout
    protocol_row pi native na na native shared_source check_client
    protocol_row codex agents r5 r5 current exact none
    protocol_row opencode agents r5 r1 stale historical preview_refresh
    protocol_row crush agents r5 r4 stale historical preview_refresh
    protocol_row gemini agents r5 r3 stale historical preview_refresh
    protocol_row cline rules r5 r2 stale historical preview_stdout
    protocol_row cursor rules r5 r1 stale historical preview_stdout
    protocol_row trae native na na native shared_source check_client
    protocol_row copilot agents r5 r1 stale historical preview_refresh
  )" "$rows" "protocol ordered, private records for 7 stale, 1 current and 2 native targets"
  protocol_spelling_pair "$src" "$canonical" "$rows" 1
  MEMOVAULT_SOURCE="$root/missing" protocol_check 0 "single" --source "$src" --check-protocol --agent codex
  assert_eq "$(protocol_row codex agents r5 r5 current exact none)" "$rows" "protocol exact managed block"
  for flag in --verify --upgrade --refresh-protocol --stdout --force --source-only --dry-run --inline \
      --register-vault --reset-env --no-pull --force-fs --help --check-protocol; do
    protocol_check 2 "reject $flag" "$flag" --check-protocol --agent codex
    protocol_check 2 "reject trailing $flag" --check-protocol --agent codex "$flag"
  done
  protocol_check 2 "mutually exclusive targets" --check-protocol --agent codex --all
  protocol_check 2 "duplicate agent" --check-protocol --agent pi --agent codex
  protocol_check 2 "duplicate all" --check-protocol --all --all
  protocol_check 2 "duplicate source" --check-protocol --source "$src" --source "$src"
  protocol_check 2 "unknown agent" --check-protocol --agent PrivateText
  protocol_check 2 "missing agent" --check-protocol --agent
  protocol_check 2 "vault override" --check-protocol --vault "$vault"
  assert_contains "$rows" 'reason=invalid_arguments' "protocol rejected option diagnostic"
  protocol_check 2 "absent source" --check-protocol --source "$root/missing"
  assert_contains "$rows" 'reason=source_unavailable' "protocol cannot compare missing source"
  assert_eq "$before" "$(protocol_snapshot)" "protocol no changes to HOME, source or vault"

  cp -R "$src" "$candidate" || { e2e_fail "protocol package fixture"; return; }
  protocol_global_error spelling_mismatch --check-protocol --source-spelling "$candidate"
  if protocol_release_gate; then
    e2e_pass "protocol staging accepts intact release"
  else
    e2e_fail "protocol staging rejected intact release"
  fi
  mv "$candidate/install/lib/protocol.sh" "$root/withheld"
  assert_exit_nonzero "protocol staging rejects missing checker" protocol_release_gate
  mv "$root/withheld" "$candidate/install/lib/protocol.sh"
  printf 'PrivateText\n' >> "$candidate/install/adapters/history/r1.md"
  assert_exit_nonzero "protocol staging rejects changed history" protocol_release_gate
  before="$(protocol_snapshot)"
  assert_exit_nonzero "protocol offline upgrade rejects changed history" \
    env MEMOVAULT_DEV_REPO="$candidate" "$installer" --upgrade --no-pull --force
  assert_eq "$before" "$(protocol_snapshot)" "protocol bad upgrade leaves installation untouched"

  cp "$src/SKILL.md" "$claude"
  protocol_check 0 "inline" --check-protocol --agent claude
  assert_eq "$(protocol_row claude skill na na inline_current inline_exact none)" "$rows" "protocol exact inline"
  protocol_check 0 "inline with spelling" --check-protocol --source "$canonical" --source-spelling "$src" --agent claude
  assert_contains "$rows" 'status=inline_current' "protocol inline takes precedence over spelling"
  printf 'PrivateText\n' >> "$claude"
  before="$(protocol_snapshot)"
  protocol_check 1 "inline edit" --check-protocol --agent claude
  assert_eq "$(protocol_row claude skill r5 unknown drift unrecognized review)" "$rows" "protocol inline edit needs review"
  assert_eq "$before" "$(protocol_snapshot)" "protocol drift leaves private files untouched"
  sed 's/alwaysApply: true/alwaysApply: false/' "$cursor" > "$root/disabled"
  mv "$cursor" "$root/official"
  cp "$root/disabled" "$cursor"
  protocol_check 1 "disabled rule" --check-protocol --agent cursor
  assert_contains "$rows" 'status=drift' "protocol changed Cursor header"
  set -- --check-protocol --source "$canonical" --source-spelling "$src"
  protocol_check 1 "disabled with spelling" "$@" --agent cursor
  assert_contains "$rows" 'status=drift reason=unrecognized' "protocol preserves disabled rule"
  sed '/^Canonical reference:/s|/tmp/[.][.]/home |/home |' "$root/official" > "$cursor"
  protocol_check 1 "mixed spelling" "$@" --agent cursor
  assert_contains "$rows" 'status=drift reason=unrecognized' "protocol rejects mixed paths"
  mv "$root/official" "$cursor"
  rows="$(cat "$cursor")"
  printf '%s' "$rows" > "$cursor"
  protocol_check 1 "old file without final newline" --check-protocol --agent cursor
  assert_contains "$rows" 'status=drift' "protocol only recognizes exact old bytes"
  protocol_check 1 "missing LF with spelling" "$@" --agent cursor
  assert_contains "$rows" 'status=drift reason=unrecognized' "protocol spelling keeps final LF significant"
  printf '%s\n' "$now" | sed '/^## MemoVault/s/$/ /' > "$codex"
  protocol_check 1 "header edit" --check-protocol --agent codex
  assert_contains "$rows" 'status=drift' "protocol header edit with intact body"
  printf '%s\n' "$now" | sed '/^## Memory protocol/s/$/ /' > "$codex"
  protocol_check 1 "body edit" --check-protocol --agent codex
  assert_contains "$rows" 'status=drift' "protocol body edit with intact header"
  protocol_check 1 "body edit with spelling" "$@" --agent codex
  assert_contains "$rows" 'status=drift reason=unrecognized' "protocol spelling keeps body edits"
  for damage in partial reversed duplicate malformed binary; do
    case "$damage" in
      partial) printf '%s\n' "$begin" ;;
      reversed) printf '%s\n' "$end" "$begin" ;;
      duplicate) printf '%s\n' "$now" "$now" ;;
      malformed) printf '%s\n' " $begin" "$end " ;;
      binary) printf '%s\000PrivateText\n%s\n' "$begin" "$end" ;;
    esac > "$codex"
    protocol_check 1 "$damage markers" --check-protocol --agent codex
    assert_contains "$rows" 'status=invalid' "protocol $damage markers"
  done
  printf 'PrivateText\n' > "$codex"
  protocol_check 1 "missing block" --check-protocol --agent codex
  assert_contains "$rows" 'status=missing' "protocol missing block"
  if [ "$(id -u)" != 0 ]; then
    chmod 000 "$codex"
    protocol_check 2 "unreadable" --check-protocol --agent codex
    chmod 600 "$codex"
    assert_contains "$rows" 'status=unreadable' "protocol unreadable"
  fi
  mv "$codex" "$root/PrivateText"
  protocol_check 1 "missing file" --check-protocol --agent codex
  assert_contains "$rows" 'status=missing' "protocol missing file"
  assert_exit_nonzero "verify still rejects missing file" "$installer" --verify --vault "$root/offline" --agent codex
  ln -s "$root/PrivateText" "$codex"
  protocol_check 2 "mixed severity" --check-protocol --all
  assert_contains "$rows" 'status=unsafe' "protocol symlink"
  assert_contains "$rows" 'agent=copilot ' "protocol checks remaining agents after unsafe path"
  protocol_check 2 "mixed severity with spelling" "$@" --all
  assert_contains "$rows" 'status=unsafe' "protocol spelling preserves unsafe target"
  assert_contains "$rows" 'reason=source_spelling_historical' "protocol spelling still explains other targets"
  mv "$HOME/.codex" "$root/unsafe"
  mkdir -p "$root/linked"
  printf '%s\n' "$now" > "$root/linked/AGENTS.md"
  ln -s "$root/linked" "$HOME/.codex"
  protocol_check 2 "linked parent" --check-protocol --agent codex
  assert_contains "$rows" 'status=unsafe' "protocol does not follow parent symlinks"

  installer="$E2E_REPO/install/install.sh"
  printf '999.0.0\n' > "$src/VERSION"
  protocol_check 2 "version mismatch" --check-protocol --source "$src" --agent cline
  assert_contains "$rows" 'reason=source_mismatch' "protocol rejects version mismatch"
  printf '%s\n' "$version" > "$src/VERSION"
  installer="$src/install/install.sh"
  assert_eq protocol_catalog=ok "$("$src/scripts/release.sh" check-protocol)" "protocol offline catalog"
  printf 'PrivateText\n' >> "$adapters/history/r1.md"
  assert_exit_nonzero "protocol reject modified history" "$src/scripts/release.sh" check-protocol
  protocol_check 2 "invalid catalog" --check-protocol --agent cline
  assert_contains "$rows" 'reason=catalog_invalid' "protocol refuses modified history"
}
protocol_suite
