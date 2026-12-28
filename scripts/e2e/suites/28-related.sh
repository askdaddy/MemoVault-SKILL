#!/usr/bin/env bash
# Never pass a draft to the helper as an argument.
related_draft() {
  printf '%s\n' --- "title: $1" "domain: $2" "tags: [$3]" --- "$4"
}

related_tree() {
  { find "$E2E_VAULT" -print; find "$E2E_VAULT" -type f -exec cksum {} +; } | LC_ALL=C sort | cksum
}

related_reject() {
  local out rc=0
  out="$(e2e_mm related "$@" 2>"$E2E_ROOT/reject")" || rc=$?
  [ "$rc" != 0 ] && [ -z "$out" ] && [ -s "$E2E_ROOT/reject" ] &&
    ! grep -q SecretDraft "$E2E_ROOT/reject" && e2e_pass "related rejected invalid input" ||
    e2e_fail "related invalid input or leaked diagnostic"
}

related_suite() {
  local E2E_VAULT="$E2E_ROOT/association" saved d out n k id spec
  mkdir -p "$E2E_VAULT"
  cp -R "$HERE/fixtures/association/tune/brain" "$E2E_VAULT/"
  d="$E2E_VAULT/brain"
  saved="$(related_tree)"
  assert_contains "$(e2e_mm related --json list)" '"kind":"neighbor","shared":"brain/network/router.md"' "cross-domain neighbor"
  related_reject --json
  related_reject list
  related_reject --json list list
  related_reject --json --draft list
  related_reject --json --draft --draft
  related_reject --json list --limit 1 --limit 2
  related_reject --json list --unknown
  related_reject --json ../bad
  for n in 0 -1 6 1.5 01 abc; do related_reject --json list --limit "$n"; done
  for spec in 'domain: ..' 'domain: /bad' 'title: twice' 'tags: [bad' 'unknown: bad'; do
    printf '%s\n' --- 'title: SecretDraft' 'domain: ok' 'tags: []' "$spec" --- | related_reject_pipe && e2e_pass "invalid draft refused" || e2e_fail "invalid draft accepted"
  done
  for spec in '\000' '\377' '\342\202' '\355\240\200' '\360\200\200\200'; do
    { related_draft SecretDraft lab '' ROUTE_71; printf '%b' "$spec"; } | related_reject_pipe && e2e_pass "invalid draft refused" || e2e_fail "invalid draft accepted"
  done
  related_reject --json --draft </dev/null
  for n in 16383 16384 16385; do
    # Four CJK characters add eight bytes beyond their character count.
    if [ "$n" = 16385 ]; then
      related_padded "$n" | related_reject_pipe && e2e_pass "invalid draft refused" || e2e_fail "invalid draft accepted"
    else
      out="$(related_padded "$n" | e2e_mm related --json --draft)"
      assert_contains "$out" '"kind":"identifier"' "UTF-8 bytes $n"
    fi
  done
  out="$(related_draft Empty network general ROUTE_710 | e2e_mm related --json --draft)" || e2e_fail "valid refusal"
  assert_eq '' "$out" "no generic or substring suggestions"
  assert_eq "$saved" "$(related_tree)" "brain only remains unchanged"
  mkdir -p "$d/a" "$d/b" "$d/.private" "$E2E_VAULT/daily"
  printf 'K42X\n' > "$d/a/Twin.md"
  printf 'K42X\n' > "$d/b/Twin.md"
  related_reject --json Twin
  for k in raw snippet; do printf '%s\n' --- "kind: $k" --- K42X > "$d/a/$k.md"; done
  printf '%s\n' --- 'status: superseded' --- K42X > "$d/a/Old.md"
  printf '%s\n' --- 'tags: [moc]' --- K42X > "$d/a/Index.md"
  for k in "$d/a/_a-MOC" "$d/.private/Hidden" "$E2E_VAULT/daily/Private"; do
    printf 'K42X\n' > "$k.md"
  done
  printf '%s\n' --- 'aliases: [Entry]' --- 'K42X' '[[Next]] [[Both]]' > "$d/a/Start.md"
  printf 'K42X\n[[Entry]]\n' > "$d/a/Prev.md"
  printf 'K42X\n[[Entry]]\n' > "$d/a/Both.md"
  printf 'K42X\n' > "$d/a/Next.md"
  ln -s Start.md "$d/a/Shortcut.md"
  out="$(e2e_mm related --json Entry)"
  assert_eq "$out" "$(e2e_mm related --json brain/a/Shortcut.md)" "alternate source spelling"
  assert_eq 2 "$(printf '%s\n' "$out"|grep -c 'Twin.md')" "both canonical twins"
  assert_eq 2 "$(printf '%s\n' "$out"|wc -l|tr -d ' ')" "no excluded or connected nodes"
  for k in Z Y X V W; do printf 'K42X K42X\n' > "$d/b/$k.md"; done
  saved="$(related_tree)"
  out="$(e2e_mm related --json Entry)"
  assert_eq 5 "$(printf '%s\n' "$out"|wc -l|tr -d ' ')" "default cap"
  for k in 1 3 5; do
    assert_eq "$(printf '%s\n' "$out"|head -n "$k")" "$(e2e_mm related --json --limit "$k" Entry)" "stable prefix $k"
  done
  assert_eq "$saved" "$(related_tree)" "no inventory changes"
  ln -s "$E2E_ROOT" "$d/escape"
  related_reject --json Entry
}
related_reject_pipe() {
  local out rc=0
  out="$(e2e_mm related --json --draft 2>"$E2E_ROOT/reject")" || rc=$?
  [ "$rc" != 0 ] && [ -z "$out" ] && [ -s "$E2E_ROOT/reject" ] && ! grep -q SecretDraft "$E2E_ROOT/reject"
}
related_padded() {
  local header bytes
  header="$(related_draft '中文标题' lab '' ROUTE_71)"
  bytes="$(printf '%s' "$header"|wc -c)"
  printf '%s%*s' "$header" "$(($1-bytes))" ''
}
related_suite

related_measurement_suite() {
  local work="$E2E_ROOT/measure" sample="$E2E_ROOT/measure/cases" dir k key out saved
  local driver="$E2E_REPO/scripts/e2e/compare.sh"
  mkdir -p "$work/old/scripts" "$work/old/install/lib" "$sample/brain/lab"
  cp "$E2E_REPO/install/lib/resolve.sh" "$work/old/install/lib/"
  cp "$E2E_REPO/VERSION" "$work/old/"
  cp -R "$E2E_REPO/scripts/lib" "$E2E_MM" "$work/old/scripts/"
  cp -R "$work/old" "$work/new"
  : > "$sample/queries.tsv"; : > "$sample/expect.tsv"
  # Independent hand-counted lists: BC, DFG, empty, E.
  for k in B C D E F G; do
    case "$k" in B|C) key=KEY_11 ;; E) key=KEY_33 ;; *) key=KEY_22 ;; esac
    printf '%s\n' "$key" > "$sample/brain/lab/$k.md"
  done
  {
    printf '1\tdraft\tFirst\tlab\t-\tKEY_11\tbrain/lab/B.md\tfirst\n'
    printf '2\tdraft\tSecond\tlab\t-\tKEY_22\tbrain/lab/D.md,brain/lab/F.md\tpair\n'
    printf '3\tdraft\tThird\tlab\t-\tKEY_00\t-\tunrelated\n'
    printf '4\tdraft\tFourth\tlab\t-\tKEY_33\t-\tmisleading\n'
  } > "$sample/trials.tsv"
  out="$("$driver" "$work/old" "$work/new" --related "$sample")" || e2e_fail "draft measurement"
  assert_contains "$out" 'precision=draft model=all hit3=2/2 fixed3=3/12 displayed=3/6 abstain=1/4 false_returns=1/2' "hand-counted precision and refusal"
  for k in check connection; do
    dir="$HERE/fixtures/association/check"
    [ "$k" != connection ] || dir="$HERE/fixtures/connection"
    saved="$(find "$dir" -type f -exec cksum {} + | sort | cksum)"
    out="$("$driver" "$work/old" "$work/new" --related "$dir")" || e2e_fail "related fixture $k"
    assert_contains "$out" 'complete=1 failures=0' "related complete $k"
    assert_eq "$saved" "$(find "$dir" -type f -exec cksum {} + | sort | cksum)" "preserve $k"
    if [ "$k" = check ]; then
      assert_contains "$out" 'precision=draft model=all hit3=7/7 fixed3=8/39 displayed=8/8 abstain=6/13 false_returns=0/6' "frozen distinct draft cases"
      assert_contains "$out" 'precision=note model=all hit3=2/2 fixed3=2/9 displayed=2/2 abstain=1/3 false_returns=0/1' "note controls"
      assert_contains "$out" 'precision=disputed model=all hit3=2/2 fixed3=2/6 displayed=2/4' "ambiguous cases separate"
    else
      assert_contains "$out" 'recovery=all k=3 stable=0/4' "no raw relation answer leak"
    fi
  done
}
related_measurement_suite

# Simulate three authorized decisions. The helper never makes them.
related_capture_suite() {
  local E2E_VAULT="$E2E_ROOT/capture-related" log p run saved body candidate
  log="$E2E_VAULT/.memovault/ledger.log"
  run="$(e2e_mm new ops Runbook --kind atom --body 'Restore procedure for REC_317')"
  assert_contains "$(e2e_mm dedupe Runbook)" 'Runbook' "duplicate checked first"
  assert_contains "$(e2e_mm read --json "$run")" 'REC_317' "verify before append"
  assert_eq "$run" "$(e2e_mm append "$run" 'Use all 18 records.')" "authorized append"
  assert_eq 1 "$(find "$E2E_VAULT/brain" -type f |wc -l|tr -d ' ')" "no duplicate"
  saved="$(cksum "$E2E_VAULT/$run")"
  assert_eq '' "$(e2e_mm dedupe Drill)" "distinct knowledge"
  candidate="$(related_draft Drill lab '' 'REC_317 replay' | e2e_mm related --json --draft)"
  assert_contains "$candidate" "\"path\":\"$run\"" "recommend the procedure"
  assert_eq 2 "$(grep -c 'event=capture' "$log")" "display is not adoption"
  assert_contains "$(e2e_mm read --json "$run")" '18 records' "inspect procedure"
  assert_eq "$candidate" "$(related_draft Drill lab '' 'REC_317 replay' | e2e_mm related --json --draft)" "recheck identity"
  body='- supports | [[brain/ops/Runbook.md]] | All 18 records matched after replay.'
  p="$(e2e_mm new lab Drill --kind atom --body "$body")"
  assert_contains "$(e2e_mm links --json --explain "$p")" '"relation":"supports"' "verified authored line"
  assert_contains "$(e2e_mm backlinks --json --explain "$run")" '"from":"brain/lab/Drill.md","to":"brain/ops/Runbook.md"' "reverse retains direction"
  assert_eq '' "$(e2e_mm related --json "$p")" "already connected"
  assert_eq "$saved" "$(cksum "$E2E_VAULT/$run")" "other endpoint unchanged"
  assert_eq '' "$(e2e_mm dedupe Garden)" "check unrelated topic first"
  assert_eq '' "$(related_draft Garden ops general Flowers | e2e_mm related --json --draft)" "no matching topic"
  p="$(e2e_mm new ops Garden --body Flowers)"
  assert_eq '' "$(e2e_mm links "$p")" "standalone note"
  assert_eq '' "$(e2e_mm unresolved)" "no dangling links"
  assert_eq 4 "$(grep -c 'event=capture' "$log")" "only authorized captures"
  assert_eq 2 "$(grep -c 'event=read' "$log")" "two real reads"
  assert_eq 0 "$(grep -Ec 'event=(recall|cite)' "$log")" "no synthetic citations or recall"

  # A move invalidates the path returned earlier. Do not adopt by title.
  e2e_mm rename "$run" Revised >/dev/null || e2e_fail "rename target"
  assert_exit_nonzero "stale path stops verification" e2e_mm read --json "$run"
  e2e_mm new other Revised --body 'Second candidate' >/dev/null
  saved="$(related_tree)"
  related_reject --json Revised
  assert_eq "$saved" "$(related_tree)" "ambiguity stops adoption"
}
related_capture_suite
