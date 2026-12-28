#!/usr/bin/env bash
# This fixture is independent of the frozen 20 recall cases.
edge_suite() {
  local E2E_VAULT="$E2E_ROOT/graph" a b msg result err="$E2E_ROOT/diagnostics"
  mkdir -p "$E2E_VAULT"/{brain/{eng,ops},daily}
  a="$E2E_VAULT/brain/eng/Task.md"
  b="$E2E_VAULT/brain/ops/Runbook.md"
  printf '%s\n' 'AlphaSeed [restore](../ops/Runbook.md#check)' > "$a"
  printf '%s\n' 'BetaSeed' > "$b"
  assert_eq 'brain/ops/Runbook.md#check' "$(e2e_mm links Task)" "relative link and fragment"
  assert_eq 'brain/eng/Task.md' "$(e2e_mm orphans)" "only Task has no incoming edge"
  result="$(e2e_mm health)"
  for msg in notes_total=2 orphan_count=1 orphan_pct=50 orphan_mode=relations_v1; do
    assert_contains "$result" "$msg" "health $msg"
  done
  assert_contains "$(e2e_mm recall AlphaSeed)" "title=Runbook" "Markdown forward"
  assert_contains "$(e2e_mm recall BetaSeed)" "title=Task" "Markdown reverse"
  printf '%s\n' '[[Runbook#first|restore]] [[Runbook]]' >> "$a"
  assert_eq 'Runbook#first' "$(e2e_mm links Task)" "one edge, prefer first Wiki spelling"
  assert_eq 'brain/eng/Task.md' "$(e2e_mm backlinks Runbook)" "one backlink per source"
  printf '%s\n' '[[Task]]' >> "$a"
  assert_eq 'brain/eng/Task.md' "$(e2e_mm orphans)" "self edge cannot hide an orphan"
  printf '%s\n' '[[Task]]' > "$E2E_VAULT/daily/Day.md"
  assert_eq '' "$(e2e_mm orphans)" "daily coverage in graph"
  assert_contains "$(e2e_mm health)" "orphan_count=1" "daily excluded from inventory coverage"
  printf '%s\n' '[[Next]]' >> "$b"
  touch "$E2E_VAULT/brain/ops/Next.md"
  result="$(e2e_mm recall AlphaSeed)"
  assert_eq 1 "$(printf '%s\n' "$result" | grep -c 'title=Runbook')" "no duplicate neighbor"
  assert_eq 0 "$(printf '%s\n' "$result" | grep -c 'title=Next')" "no second hop"
  assert_eq 0 "$(e2e_mm recall AlphaSeed --no-graph | grep -c 'title=Runbook')" "graph disabled"
  printf '%s\n' '[[Restore Drill]] [bad](../../../../outside.md) [[Twin]] [[Missing]]' \
    '`[[Example]]` [head](#heading) [url](https://example.org)' > "$a"
  touch "$E2E_VAULT/brain/ops/Restore.md" "$E2E_VAULT/brain/ops/Restore Drill.md" \
    "$E2E_VAULT"/brain/{eng,ops}/Twin.md
  assert_eq '' "$(e2e_mm backlinks Restore)" "no prefix match"
  assert_eq 'Missing' "$(e2e_mm unresolved 2>"$err")" "only missing text on stdout"
  assert_contains "$(cat "$err")" "ambiguous reference" "ambiguity diagnostic"
  assert_contains "$(cat "$err")" "unsafe reference" "unsafe diagnostic"
  ln -s "$E2E_ROOT/diagnostics" "$E2E_VAULT/brain/escape.md"
  assert_exit_nonzero "inventory failure cannot mean zero missing" e2e_mm unresolved
  edges_complete=yes
}
edges_complete=no
edge_suite
assert_eq yes "$edges_complete" "edge suite complete"

numeric_suite() {
  local E2E_VAULT dir order n src
  for order in '1 001' '001 1'; do
    E2E_VAULT="$E2E_ROOT/numeric-${order%% *}"
    dir="$E2E_VAULT/brain/x"
    mkdir -p "$dir"
    for n in $order; do
      src=Num; [ "$n" = 001 ] && src=Padded
      printf '[[%s]]\n' "$n" > "$dir/$src.md"
      printf 'target %s\n' "$n" > "$dir/$n.md"
    done
    for n in $order; do
      src=Num; [ "$n" = 001 ] && src=Padded
      assert_eq "target $n" "$(e2e_mm read "$n")" "numeric name $n"
      assert_eq "brain/x/$src.md" "$(e2e_mm backlinks "$n")" "numeric catalog $n"
      assert_eq "brain/x/$src.md" "$(e2e_mm backlinks "brain/x/$n.md")" "numeric path $n"
    done
  done
}
numeric_suite

filter_suite() {
  local E2E_VAULT dir eol fmt type prop out before
  for eol in LF CRLF; do
    E2E_VAULT="$E2E_ROOT/filter-$eol"
    dir="$E2E_VAULT/brain/x"
    mkdir -p "$dir"
    fmt='%s\n'; [ "$eol" = CRLF ] && fmt='%s\r\n'
    printf "$fmt" --- 'kind: atom' 'heat: growing' 'title: Seed' --- \
      'FilterToken [[out-raw]] [[out-snippet]] [[out-superseded]]' > "$dir/Seed.md"
    for type in raw snippet superseded; do
      prop="kind: $type"; [ "$type" = superseded ] && prop="status: $type"
      printf "$fmt" --- "$prop" --- FilterToken > "$dir/full-$type.md"
      printf "$fmt" --- "${prop%%:*}: \"$type\"" --- Hidden > "$dir/out-$type.md"
      printf "$fmt" --- "${prop%%:*}: '$type'" --- '[[Seed]]' > "$dir/in-$type.md"
    done
    before="$(cksum "$dir"/*.md)"
    e2e_mm read Seed > "$E2E_ROOT/filter-read"
    cmp "$dir/Seed.md" "$E2E_ROOT/filter-read" || e2e_fail "$eol read changed bytes"
    out="$(e2e_mm recall FilterToken --limit 20)"
    assert_eq 1 "$(printf '%s\n' "$out" | grep -c '^path=')" "$eol full, outgoing and incoming filters"
    assert_contains "$out" 'path=brain/x/Seed.md title=Seed kind=atom heat=growing ' "$eol properties"
    assert_contains "$(e2e_mm recall --json FilterToken)" '"title":"Seed","kind":"atom","heat":"growing"' "$eol JSON properties"
    assert_eq brain/x/Seed.md "$(e2e_mm search FilterToken | cut -d: -f1)" "$eol search defaults"
    for type in raw snippet superseded; do
      assert_eq "brain/x/Seed.md brain/x/full-$type.md" \
        "$(e2e_mm search FilterToken "--include-$type" | cut -d: -f1 | LC_ALL=C sort | paste -sd ' ' -)" "$eol opt in $type only"
    done
    assert_eq 'path=brain/x/Seed.md path=brain/x/full-superseded.md path=brain/x/in-superseded.md path=brain/x/out-superseded.md' \
      "$(e2e_mm recall FilterToken --include-superseded | cut -d' ' -f1 | LC_ALL=C sort | paste -sd ' ' -)" "$eol recall override"
    assert_eq "$before" "$(cksum "$dir"/*.md)" "$eol filtering leaves notes intact"
  done
}
filter_suite

explanation_suite() {
  local E2E_VAULT="$E2E_ROOT/explanation" out from to kind why key one back log
  cp -R "$HERE/fixtures/reasons" "$E2E_VAULT"
  out="$(e2e_mm links --json --explain Drill)"
  assert_eq 14 "$(e2e_mm links Drill | wc -l | tr -d ' ')" "legacy fourteen links"
  assert_eq 14 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "fourteen distinct explained links"
  while IFS=$'\t' read -r key from to kind why; do
    one="$(printf '%s\n' "$out" | grep -F "\"path\":\"$to\"")"
    back="$(e2e_mm backlinks --json --explain "$to")"
    assert_eq "$from" "$(e2e_mm backlinks "$to")" "legacy backlink $to"
    assert_contains "$one" "\"via\":\"$from\",\"direction\":\"outgoing\"" "forward traversal $to"
    assert_contains "$back" "\"via\":\"$to\",\"direction\":\"incoming\"" "reverse traversal $to"
    assert_eq "${one#*\"outgoing\",\"from\":}" "${back#*\"incoming\",\"from\":}" "same evidence from both ends $to"
    assert_contains "$back" "\"from\":\"$from\",\"to\":\"$to\",\"relation\":\"$kind\"" "author direction $to"
    if [ "$why" = - ]; then
      assert_contains "$one" '"reason":null,"status":"missing_reason"' "empty reason $kind"
    else
      assert_contains "$one" "\"reason\":\"$why\",\"status\":\"stated\"" "exact reason $kind"
    fi
  done < "$E2E_VAULT/expect.tsv"
  for key in links backlinks; do
    assert_exit_nonzero "explain needs JSON" e2e_mm "$key" --explain Drill
    assert_exit_nonzero "no partial details" e2e_mm "$key" --json Drill
    assert_exit_nonzero "reject trailing arguments" e2e_mm "$key" --json --explain Drill extra
  done
  assert_exit_nonzero "recall explain needs JSON" e2e_mm recall --explain DrillNeedle
  assert_exit_nonzero "duplicate option" e2e_mm recall --json --explain --explain DrillNeedle
  assert_eq no "$(if [ -f "$E2E_VAULT/.memovault/ledger.log" ] || [ -f "$E2E_VAULT/.memovault/health-snap.log" ]; then echo yes; else echo no; fi)" "link inspection is read only"

  local dir="$E2E_VAULT/brain/lab"
  mkdir -p "$E2E_VAULT/brain/other"
  printf '%s\n' --- 'aliases: [Book]' --- other > "$dir/Runbook.md"
  touch "$dir/Twin.md" "$E2E_VAULT/brain/other/Twin.md"
  printf '%s\r\n' --- 'ignored: [[Book]]' --- 'PilotNeedle' \
    '- supports | [[Runbook#step|B]] | Recovered | verified.' \
    '- contradicts | [B](Runbook.md#second) | The second trial failed.' \
    '- supports | [[Book]] | The third trial passed.' \
    '- invented | [[Book]] | Unknown type.' '- related | [[Book]]' \
    '- related | [[Book]] | Two links [[Twin]]' '[[Book]]' \
    '- requires |' '[[Book]] | split' '- supports | [[Missing]] | Missing.' \
    '- requires | [[Pilot]] | Self.' '- related | [[Twin]] | Ambiguous.' \
    '- supports | [external](https://example.org/) | External.' \
    '- supports | [unsafe](../../../../outside.md) | Unsafe.' \
    '\[[Book]] ![[Book]] `[[Book]]`' '~~~' '[[Book]]' '~~~' > "$dir/Pilot.md"
  out="$(e2e_mm links --json --explain Pilot)"
  assert_eq 1 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "one canonical target"
  assert_contains "$out" '"reason":"Recovered | verified.","status":"stated","conflict":true' "inner bars survive"
  assert_contains "$out" '"relation":"contradicts","reason":"The second trial failed.","status":"stated","conflict":true' "conflicting evidence retained"
  assert_eq 8 "$(printf '%s\n' "$out" | awk -F '"via":' '{print NF-1}')" "all eight genuine occurrences only"
  assert_eq 5 "$(printf '%s\n' "$out" | awk -F '"status":"untyped"' '{print NF-1}')" "unknown, missing delimiter, multi-link, ordinary and split"
  assert_eq 'Runbook#step' "$(e2e_mm links Pilot 2>/dev/null | head -1)" "existing Wiki preference"
  printf '%s\n' '- example | [[brain/other/Twin]] | Separate destination.' >> "$dir/Pilot.md"
  back="$(e2e_mm backlinks --json --explain brain/other/Twin.md)"
  assert_contains "$back" '"reason":"Separate destination."' "disambiguated same name"
  assert_eq 0 "$(printf '%s' "$back" | grep -c 'verified\|conflict":true')" "no cross-pair contamination"
}
explanation_suite
