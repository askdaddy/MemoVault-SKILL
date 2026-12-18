#!/usr/bin/env bash
# All paths, including the sibling control, are disposable harness fixtures.
path_suite() {
  local root="$E2E_ROOT/path #3 [QA] & test" rel file initial saved ctl dest
  mkdir -p "$root/anchor"
  local E2E_VAULT="$root/anchor/../notes" other="$root/notes-control"
  mkdir -p "$other"
  ctl="$other/control.md"
  echo "untouched" > "$ctl"
  saved="$(cksum "$ctl")"
  rel="$(e2e_mm new '团队 QA' 'First [draft]' --kind atom --tags qa --body 'samplemarker')"
  file="$E2E_VAULT/$rel"
  assert_file "$file" "custom vault with Unicode and spaces"
  initial="$(cksum "$file")"
  assert_eq "$rel" "$(e2e_mm by-tag qa)" "literal tag result under special root"
  dest="$(e2e_mm new test Link --body '[[First [draft]]]' --kind atom)"
  assert_contains "$(e2e_mm backlinks "$rel")" "$dest" "literal graph path under special root"
  assert_contains "$(e2e_mm read 'First [draft]')" samplemarker "literal title"
  assert_contains "$(e2e_mm read "$file")" samplemarker "vault absolute path"
  assert_contains "$(e2e_mm read "${rel%.md}")" samplemarker "vault relative stem"
  ln -s "$rel" "$E2E_VAULT/alias.md"
  assert_contains "$(e2e_mm read 'alias.md')" samplemarker "internal file link"
  ln -s '团队 QA' "$E2E_VAULT/brain/team"
  assert_contains "$(e2e_mm read 'brain/team/First [draft].md')" samplemarker "internal directory link"
  assert_exit_nonzero "reject sibling read" e2e_mm read "$ctl"
  assert_exit_nonzero "reject sibling append" e2e_mm append "$ctl" "rejected"
  assert_exit_nonzero "reject sibling prepend" e2e_mm prepend "$ctl" "rejected"
  assert_exit_nonzero "reject sibling rename" e2e_mm rename "$ctl" "forbidden"
  assert_exit_nonzero "reject sibling promotion" e2e_mm promote "$ctl"
  assert_exit_nonzero "reject sibling move source" e2e_mm move "$ctl" "brain/dst/"
  assert_exit_nonzero "reject parent component" e2e_mm read "../notes-control/control.md"
  assert_exit_nonzero "reject invalid domain" e2e_mm new ../other invalid
  assert_exit_nonzero "reject invalid index" e2e_mm moc ../other
  assert_exit_nonzero "reject ambiguous filename" e2e_mm new domain $'bad\nname'
  ln -s "$other" "$E2E_VAULT/brain/remote"
  ln -s "$ctl" "$E2E_VAULT/brain/leaf.md"
  assert_exit_nonzero "reject outside link" e2e_mm read brain/leaf.md
  assert_exit_nonzero "reject linked creation" e2e_mm new remote invalid
  assert_exit_nonzero "reject recursive external link" e2e_mm recall marker
  assert_exit_nonzero "reject unsafe rewrite before rename" e2e_mm rename "$rel" renamed
  assert_exit_nonzero "reject linked move destination" e2e_mm move "$rel" "brain/remote/new/"
  assert_eq no "$([ -d "$other/new" ] && echo yes || echo no)" "no rejected destination folders"
  assert_eq no "$([ -e "$other/invalid.md" ] && echo yes || echo no)" "no rejected file"
  assert_eq "$initial" "$(cksum "$file")" "source unchanged on rejection"
  ln -s "$other/missing" "$E2E_VAULT/brain/dangling"
  assert_exit_nonzero "reject dangling link" e2e_mm new dangling invalid
  ln "$ctl" "$E2E_VAULT/shared.md"
  assert_exit_nonzero "reject multiply linked file" e2e_mm append shared.md rejected

  E2E_VAULT="$root/metadata"
  mkdir -p "$E2E_VAULT/.memovault"
  ln -s "$ctl" "$E2E_VAULT/.memovault/ledger.log"
  assert_exit_nonzero "guard ledger before capture" e2e_mm new work refused
  assert_eq no "$([ -e "$E2E_VAULT/brain" ] && echo yes || echo no)" "rejected capture left no folders"
  unlink "$E2E_VAULT/.memovault/ledger.log"
  ln -s "$ctl" "$E2E_VAULT/.memovault/health-snap.log"
  assert_exit_nonzero "guard health snapshot" e2e_mm health
  ln -s "$other" "$E2E_VAULT/daily"
  assert_exit_nonzero "guard daily directory" e2e_mm daily:append rejected
  assert_eq "$saved" "$(cksum "$ctl")" "sibling fixture unchanged"
}
path_suite
