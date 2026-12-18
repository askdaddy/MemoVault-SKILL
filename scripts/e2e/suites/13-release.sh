#!/usr/bin/env bash
# Sourced after 09-upgrade.sh. The release transport is local even in CI.
rel="$E2E_ROOT/release"
dest="$rel/home/.agents/skills/memovault"
mkdir -p "$rel/bin" "$rel/home/.codex"
e2e_mk_full_tree "$dest" 0.9.9
e2e_mk_full_tree "$rel/tree" 0.10.0
printf '# custom\n' > "$dest/env.sh"
printf '/path with spaces\n' > "$dest/.source-origin"
printf 'keep\n' > "$rel/home/.codex/AGENTS.md"
cat > "$rel/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "$*" >> "$REL/network"
if [ "$4" = "repos/askdaddy/MemoVault-SKILL/immutable-releases" ]; then
  echo "${TEST_POLICY-false}"
  exit 0
fi
if [ "$1 $2" = "release verify" ]; then
  [ "${TEST_ATTESTED-1}" = 1 ] || exit 1
  printf 'pkg:github/%s@%s\t%s\n' "${TEST_PACKAGE-askdaddy/memovault-skill}" \
    "${TEST_SUBJECT_TAG-$3}" "${TEST_SUBJECT_SHA-$TEST_SHA}"
  exit 0
fi
if [[ "$*" == *'.immutable == true'* ]]; then
  [ "${TEST_IMMUTABLE-1}" = 1 ] || exit 0
fi
[ "$4" = "repos/askdaddy/MemoVault-SKILL/releases/latest" ] ||
  [ "$4" = "repos/askdaddy/MemoVault-SKILL/releases/tags/${TEST_TAG-v0.10.0}" ] || exit 1
printf '%s\n' "${TEST_TAG-v0.10.0}"
GH
cat > "$rel/bin/git" <<'GIT'
#!/usr/bin/env bash
sha="${TEST_SHA-487947dc30073b7f864debb331043fdd8111eb16}"
case "$1" in
  ls-remote)
    printf '%s\t%s\n' 0000000000000000000000000000000000000001 "$4"
    printf '%s\t%s\n' "$sha" "$5" ;;
  init) mkdir -p "$3" ;;
  -C)
    case "$3" in
      fetch) exit 0 ;;
      rev-parse) echo "${TEST_COMMIT-$sha}" ;;
      archive) tar -cf - -C "$REL/tree" . ;;
      *) exit 1 ;;
    esac ;;
  *) exit 1 ;;
esac
GIT
chmod +x "$rel/bin/"*
release_mm() (
  unset MEMOVAULT_DEV_REPO MEMOVAULT_SOURCE XDG_STATE_HOME
  export HOME="$rel/home" REL="$rel" PATH="$rel/bin:$PATH"
  "$dest/scripts/memovault.sh" "$@"
)
assert_eq 0.9.9 "$(release_mm version)" "offline version"
release_mm preflight >/dev/null
assert_eq no "$([ -e "$rel/network" ] && echo yes || echo no)" "offline preflight"
assert_eq newer "$(mm_vercmp 0.10.0 0.9.9)" "compare components numerically"
assert_exit_nonzero "reject leading zeros" mm_valid_version 1.01.0
assert_exit_nonzero "reject prerelease" mm_valid_version 1.1.1-rc
assert_exit_nonzero "reject malformed pin" release_mm upgrade --version main
assert_exit_nonzero "reject unavailable pin" release_mm upgrade --version 0.8.0
TEST_TAG=v0.10.0-rc assert_exit_nonzero "ignore prerelease" release_mm check-update
TEST_TAG='' assert_exit_nonzero "missing release fails closed" release_mm check-update
assert_contains "$(release_mm check-update)" "status=update-available installed=0.9.9 tag=v0.10.0 commit=487947dc30073b7f864debb331043fdd8111eb16" "resolve annotated tag"
assert_contains "$(release_mm upgrade --dry-run)" "dry-run: no changes" "preview"
assert_eq no "$([ -d "$rel/home/.agents/backups" ] && echo yes || echo no)" "preview creates no backup"
TEST_COMMIT=invalid assert_exit_nonzero "reject moved tag" release_mm upgrade
printf 'version: 0.8.0\n' > "$rel/tree/SKILL.md"
assert_exit_nonzero "reject inconsistent tree" release_mm upgrade
e2e_mk_full_tree "$rel/tree" 0.10.0
printf '#!/usr/bin/env bash\nexit 1\n' > "$rel/tree/scripts/memovault.sh"
assert_exit_nonzero "reject broken preflight" release_mm upgrade
assert_eq 0.9.9 "$(release_mm version)" "recover previous helper"
e2e_mk_full_tree "$rel/tree" 0.10.0
assert_contains "$(release_mm upgrade --version 0.10.0)" "upgrade: done" "upgrade by tag"
assert_eq 0.10.0 "$(release_mm --version)" "installed version"
assert_eq '# custom' "$(cat "$dest/env.sh")" "preserve env"
assert_eq '/path with spaces' "$(cat "$dest/.source-origin")" "preserve origin"
assert_eq keep "$(cat "$rel/home/.codex/AGENTS.md")" "preserve agent rules"
assert_contains "$(release_mm upgrade)" "already up to date" "same version no-op"
printf '0.11.0\n' > "$dest/VERSION"
assert_exit_nonzero "block implicit downgrade with force" release_mm upgrade --force
assert_exit_nonzero "block unforced downgrade" release_mm upgrade --version 0.10.0
assert_contains "$(release_mm upgrade --version 0.10.0 --force)" "upgrade: done" "explicit rollback"
