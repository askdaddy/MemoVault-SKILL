#!/usr/bin/env bash
# Published releases only. The installer runs this in a subshell so replacing
# the installed installer does not change which code handles recovery.

mm_skill_lock() {
  node - "$@" <<'JS'
const fs = require('fs')
const [mode, path, saved, tag, commit] = process.argv.slice(2)
const read = p => JSON.parse(fs.readFileSync(p, 'utf8'))
const lock = mode === 'restore' && !fs.existsSync(path) ? read(saved) : read(path)
const entry = lock.skills.memovault
if (mode === 'restore') {
  lock.skills.memovault = read(saved).skills.memovault
  const tmp = path + '.memovault-' + process.pid
  fs.writeFileSync(tmp, JSON.stringify(lock, null, 2) + '\n', {flag:'wx', mode:0o600})
  fs.renameSync(tmp, path)
} else if (mode === 'owner' && !entry) {
  process.stdout.write('native')
} else {
  if (entry?.source !== 'askdaddy/MemoVault-SKILL') throw Error('Unexpected skill owner')
  if (mode === 'verify') {
    const assert = require('assert')
    assert.strictEqual(entry.commit, commit)
    assert.strictEqual(entry.ref, tag)
    const other = read(saved).skills
    delete other.memovault
    delete lock.skills.memovault
    assert.deepStrictEqual(lock.skills, other)
  } else process.stdout.write('skills.sh')
}
JS
}

mm_validate_release_tree() {
  local tree="$1" file
  local special
  [ -d "$tree" ] && [ ! -L "$tree" ] || return 1
  special="$(find "$tree" ! -type d ! -type f -print)" || return 1
  [ -z "$special" ] || return 1
  mm_is_full_tree "$tree" && [ -x "$tree/scripts/memovault.sh" ] &&
    [ "$(mm_version_of "$tree")" = "${RELEASE_TAG#v}" ] &&
    [ "$(awk '/^version: / {print $2}' "$tree/SKILL.md")" = "${RELEASE_TAG#v}" ] ||
      return 1
  if grep -Fq 'lib/observe.sh' "$tree/scripts/memovault.sh"; then
    for file in observe.sh window.awk report.awk bench.sh; do
      [ -s "$tree/scripts/lib/$file" ] || return 1
    done
  fi
  for file in install/install.sh install/lib/resolve.sh scripts/lib/fs.sh scripts/lib/obs.sh; do
    [ -s "$tree/$file" ] || return 1
  done
  mm_validate_protocol_package "$tree" || return 1
  if grep -Fq 'lib/access.awk' "$tree/scripts/lib/obs.sh"; then
    [ -s "$tree/scripts/lib/access.awk" ] || return 1
  fi
  for file in "$tree"/scripts/memovault.sh "$tree"/scripts/lib/*.sh \
              "$tree"/install/install.sh "$tree"/install/lib/*.sh; do
    bash -n "$file" || return 1
  done
  if [ "$(mm_vercmp "${RELEASE_TAG#v}" 0.12.0)" != older ] ||
     grep -Fq 'lib/relations.sh' "$tree/scripts/memovault.sh"; then
    [ -s "$tree/scripts/lib/relations.sh" ] && [ -s "$tree/scripts/lib/relations.awk" ] || return 1
  fi
  if [ "$(mm_vercmp "${RELEASE_TAG#v}" 0.12.0)" != older ] ||
     grep -Fq 'lib/rewrite.awk' "$tree/scripts/memovault.sh"; then
    [ -s "$tree/scripts/lib/rewrite.sh" ] && [ -s "$tree/scripts/lib/rewrite.awk" ] || return 1
  fi
  if [ "$(mm_vercmp "${RELEASE_TAG#v}" 0.11.0)" = newer ]; then
    [ -s "$tree/scripts/lib/path.sh" ] && [ -s "$tree/scripts/lib/output.awk" ] || return 1
  fi
  if [ "$(mm_vercmp "${RELEASE_TAG#v}" 0.11.0)" != older ]; then
    for file in scripts/lib/trace.awk install/lib/release.sh install/lib/upgrade.sh; do
      [ -s "$tree/$file" ] || return 1
    done
  fi
}

mm_upgrade_rollback() {
  local result=$?
  trap - EXIT HUP INT TERM
  if [ "$result" != 0 ] && [ -n "$backup" ] && [ -d "$backup/source" ]; then
    mm_log "upgrade failed, restoring backup at $backup"
    if [ -e "$SOURCE" ]; then
      mv "$SOURCE" "$backup/failed" || { mm_log "manual recovery required"; exit 1; }
    fi
    mv "$backup/source" "$SOURCE" || mm_log "manual recovery required"
    if [ "$owner" = skills.sh ]; then
      mm_skill_lock restore "$lock" "$backup/lock.json" ||
        mm_log "restore the MemoVault lock entry from $backup/lock.json"
    fi
  fi
  if [ -n "$stage" ] && [ -d "$stage" ]; then rm -rf "$stage"; fi
  exit "$result"
}

mm_release_upgrade() (
  owner=native
  # Keep recovery state available to the subshell EXIT trap.
  lock="$HOME/.agents/.skill-lock.json" backup="" stage=""
  [ -z "$AGENTS" ] && [ "$VAULT_CLI$RESET_ENV$DO_REGISTER$INLINE" = 0000 ] ||
    mm_die "release upgrades preserve configuration, run the installer separately to change it"
  [ -d "$SOURCE" ] && [ ! -L "$SOURCE" ] && [ ! -e "$SOURCE/.git" ] &&
    mm_is_full_tree "$SOURCE" || mm_die "expected an installed skill directory, not a checkout"
  current="$(mm_version_of "$SOURCE")"
  mm_release_target "$current" "$REQUESTED" || exit 1
  case "$RELEASE_STATUS" in
    current) [ "$FORCE" = 1 ] || { mm_note "already up to date"; exit 0; } ;;
    ahead) [ -n "$REQUESTED" ] && [ "$FORCE" = 1 ] ||
      mm_die "downgrade requires an explicit --version and --force" ;;
  esac

  if [ -n "${XDG_STATE_HOME:-}" ]; then lock="$XDG_STATE_HOME/skills/.skill-lock.json"; fi
  if [ "$SOURCE" -ef "$HOME/.agents/skills/memovault" ] && [ -f "$lock" ]; then
    owner="$(mm_skill_lock owner "$lock")" || mm_die "cannot determine skills.sh ownership"
  fi
  mm_note "upgrade: $owner -> $RELEASE_TAG at $RELEASE_SHA"
  if [ "$owner" = skills.sh ]; then
    command -v npx >/dev/null || mm_die "skills.sh upgrade requires npx"
  fi
  [ "$DRY_RUN" = 0 ] || { mm_note "dry-run: no changes"; exit 0; }

  umask 077
  backups="$HOME/.agents/backups"
  mkdir -p "$backups" || exit 1
  stage="$(mktemp -d "$backups/.memovault-stage.XXXXXX")" || exit 1
  trap mm_upgrade_rollback EXIT
  trap 'exit 1' HUP INT TERM
  # Always fetch a reference tree before touching the installed skill.
  git init -q "$stage/repo" &&
    git -C "$stage/repo" fetch -q --depth=1 "$MM_REMOTE" "refs/tags/$RELEASE_TAG" &&
    [ "$(git -C "$stage/repo" rev-parse 'FETCH_HEAD^{commit}')" = "$RELEASE_SHA" ] ||
      mm_die "downloaded tag does not match the selected commit"
  mkdir "$stage/source" &&
    git -C "$stage/repo" archive "$RELEASE_SHA" | tar -xf - -C "$stage/source" ||
      mm_die "cannot stage release"
  mm_validate_release_tree "$stage/source" || mm_die "inconsistent release tree"

  backup="$(mktemp -d "$backups/memovault-$current.XXXXXX")" || exit 1
  if [ "$owner" = skills.sh ]; then
    cp -p "$lock" "$backup/lock.json" || exit 1
  fi
  mm_note "backup=$backup"
  mv "$SOURCE" "$backup/source" || exit 1
  if [ "$owner" = skills.sh ]; then
    (cd "$stage" && npx -y skills@1.11.0 add "$MM_REPO#$RELEASE_TAG" \
      --skill memovault --global --agent codex --yes --no-telemetry --no-config --json) ||
      mm_die "skills.sh install failed"
    mm_skill_lock verify "$lock" "$backup/lock.json" "$RELEASE_TAG" "$RELEASE_SHA" ||
      mm_die "skills.sh lock verification failed"
  else
    mv "$stage/source" "$SOURCE" || exit 1
  fi
  mm_validate_release_tree "$SOURCE" || mm_die "installed release verification failed"
  if [ "$owner" = skills.sh ]; then
    diff -qr "$stage/source" "$SOURCE" >/dev/null ||
      mm_die "installed files differ from the verified commit"
  fi
  for config in env.sh .source-origin; do
    if [ -f "$backup/source/$config" ]; then
      cp -p "$backup/source/$config" "$SOURCE/$config" || exit 1
    fi
  done
  preflight="$(AGENT_MEMO_VAULT="$stage/test-vault" "$HELPER" preflight)" &&
    [[ "$preflight" == "runtime=shell "* ]] || mm_die "installed preflight failed"
  mm_note "upgrade: done ($current -> ${RELEASE_TAG#v})"
  exit 0
)
