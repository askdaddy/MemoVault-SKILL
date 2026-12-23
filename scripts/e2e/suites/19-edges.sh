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
