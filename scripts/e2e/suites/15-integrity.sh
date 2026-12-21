#!/usr/bin/env bash
# Reuse the offline release transport and disposable installation from suite 13.
integrity_suite() {
  local TEST_SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa TEST_TAG=v0.11.1 before
  export TEST_SHA TEST_TAG
  policy_check() (
    export PATH="$rel/bin:$PATH" REL="$rel"
    . "$E2E_REPO/install/lib/release.sh"
    mm_release_policy_enabled
  )
  assert_exit_nonzero "refuse tagging with mutable releases" policy_check
  if TEST_POLICY=true policy_check; then
    e2e_pass "allow immutable release policy"
  else
    e2e_fail "allow immutable release policy" "enabled policy was rejected"
  fi
  before="$(cat "$dest/VERSION")"
  TEST_TAG=v0.10.0 assert_exit_nonzero "reject changed historical tag" release_mm check-update
  TEST_TAG=v0.9.9 assert_exit_nonzero "reject unknown historical release" release_mm check-update
  assert_contains "$(TEST_TAG=v0.11.0 TEST_SHA=6329596e5970aae362d9395516f7eb0906f5ff1f release_mm check-update)" \
      "tag=v0.11.0" "recognize reviewed v0.11.0"
  TEST_IMMUTABLE=0 assert_exit_nonzero "reject mutable release" release_mm upgrade
  TEST_ATTESTED=0 assert_exit_nonzero "reject missing proof" release_mm upgrade
  TEST_PACKAGE=other/skill assert_exit_nonzero "reject wrong package" release_mm upgrade
  TEST_SUBJECT_TAG=v0.11.2 assert_exit_nonzero "reject wrong attested tag" release_mm upgrade
  TEST_SUBJECT_SHA=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb \
    assert_exit_nonzero "reject wrong attested SHA" release_mm upgrade --version 0.11.1
  assert_eq "$before" "$(cat "$dest/VERSION")" "proof failures leave installation alone"
  e2e_mk_full_tree "$rel/tree" 0.11.1
  assert_contains "$(release_mm upgrade --dry-run)" 'dry-run: no changes' "preview verified release"
  assert_contains "$(release_mm upgrade --version 0.11.1)" 'upgrade: done' "install attested release"
  assert_eq 0.11.1 "$(release_mm version)" "attested version"
  if command -v node >/dev/null 2>&1; then
    # Simulate an incorrect CLI copy with a correct lock entry.
    local lock="$rel/home/.agents/.skill-lock.json"
    printf '%s\n' '{"skills":{"memovault":{"source":"askdaddy/MemoVault-SKILL","commit":"old"},"other":{"keep":true}}}' > "$lock"
    cat > "$rel/bin/npx" <<'CLI'
#!/usr/bin/env bash
dest="$HOME/.agents/skills/memovault"
mkdir -p "$dest"
cp -R "$REL/tree/." "$dest"
echo '# modified' >> "$dest/scripts/memovault.sh"
printf '{"skills":{"memovault":{"source":"askdaddy/MemoVault-SKILL","commit":"%s","ref":"%s"},"other":{"keep":true}}}\n' \
  "$TEST_SHA" "$TEST_TAG" > "$HOME/.agents/.skill-lock.json"
CLI
    chmod +x "$rel/bin/npx"
    local failure
    failure="$(release_mm upgrade --force 2>&1)"
    assert_contains "$failure" "differ from the verified commit" "detect modified skills.sh tree"
    assert_eq old "$(node -p 'require(process.argv[1]).skills.memovault.commit' "$lock")" "restore lock entry"
    assert_eq true "$(node -p 'require(process.argv[1]).skills.other.keep' "$lock")" "keep unrelated entry"
    assert_eq '# custom' "$(cat "$dest/env.sh")" "restore configuration after failed copy"
  fi
  assert_exit_nonzero "reject partial installer" bash -s -- --dry-run < "$E2E_REPO/install/install.sh"
}
integrity_suite
