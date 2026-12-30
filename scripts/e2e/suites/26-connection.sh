#!/usr/bin/env bash
# Keep the release fixture and the connection experiment independent.
connection_snapshot() {
  { find "$@" -print && find "$@" -type f -exec cksum {} +; } | sort | cksum
}

connection_reject() {
  local label="$1" reason="$2" rc=0
  shift 2
  "$driver" "$@" > "$work/output" 2> "$work/error" || rc=$?
  assert_eq 2 "$rc" "comparison rejects $label"
  assert_eq 0 "$(wc -c < "$work/output" | tr -d ' ')" "$label has no partial result"
  assert_eq 1 "$(grep -Fxc "comparison=unavailable reason=$reason failures=1" "$work/error")" \
    "$label has a bounded diagnostic"
}

connection_suite() {
  local driver="$HERE/compare.sh" work="$E2E_ROOT/connection"
  local old="$work/old" new="$work/new" tiny="$work/private"
  local sample="$HERE/fixtures/connection" saved out rc=0
  mkdir -p "$old/scripts" "$old/install/lib" "$tiny/brain/lab" || return 1
  cp "$E2E_REPO/install/lib/resolve.sh" "$old/install/lib/"
  cp "$E2E_REPO/VERSION" "$old/"
  cp -R "$E2E_REPO/scripts/lib" "$E2E_MM" "$old/scripts/"
  cp -R "$old" "$new"
  printf 'PrivateText\n' > "$tiny/brain/lab/Secret.md"
  : > "$tiny/expect.tsv"
  : > "$tiny/queries.tsv"
  saved="$(connection_snapshot "$sample" "$E2E_VAULT" "$tiny")"
  out="$("$driver" "$old" "$new" --explore "$sample")" || rc=$?
  assert_eq 0 "$rc" "isolated comparison"
  assert_contains "$out" 'historical_snapshot=unavailable' "no invented historical match"
  assert_contains "$out" 'nodes=4 directed=3 pairs=2 mutual=1 cross_edges=1 isolated=1 no_incoming=2 components=2 largest=3 one_hop=4 two_hop=2' "independent graph counts"
  assert_contains "$out" 'queries=7 duplicate=1 unresolved=1 conflicting_rows=0' "independent relevance groups"
  assert_contains "$out" 'coverage=base-off k=1 first=4/4' "off isolates every entry"
  assert_contains "$out" 'forward=3/3 reverse=1/1 one=4/4 cross=2/2 two=0/2' "graph direction and distance"
  assert_contains "$out" 'ranking=candidate-on k=5 hit=3/3 mrr=0.611111 false_returns=1/2' "acceptable sets and misses"
  assert_contains "$out" 'discovery=graph k=3 worst=0/4 best=0/4 cross_worst=0/2 cross_best=0/2 empty=4 zero_target=4' "hide both directions"
  assert_contains "$out" 'drafts=tags top3=1/1 top5=1/1 precision3=1/6 displayed_precision=1/3 abstained=1/2 false_returns=0/1' "cold start denominators"
  assert_contains "$out" 'capability=explain arm=candidate status=measured edges=3' "explain coverage uses fixed directed edges"
  assert_contains "$out" 'typed=1/3 stated=1/3 candidates=1/3 multiple=1/3 conflicts=0/3 matched=1/1 reviewed=0/1 correct=unavailable' "judged cases are separate from coverage"
  assert_contains "$out" "capability=related status=not_measured mode=--related" "dedicated association mode"
  assert_contains "$out" 'exploration=candidate k=5 one=4/4 two=2/2' "explicit second hop"
  assert_contains "$out" 'verified_edges=8/8 verified_paths=6/6 expected_paths=1/1' "both original edges verified"
  assert_contains "$out" 'unchanged=off_and_on matched=11/11' "exploration keeps ordinary rankings"
  assert_eq 'complete=1 failures=0' "$(printf '%s\n' "$out" | tail -1)" "comparison complete"
  case "$out" in
    *IngressKey*|*Gateway*|*brain/*|*"$work"*) e2e_fail "comparison spilled input" ;;
  esac
  connection_reject overlap overlap "$old" "$old"
  connection_reject caller caller "$old" "$new" --fixture "$E2E_VAULT"
  ln -s "$E2E_VAULT" "$tiny/escape"
  connection_reject symlink fixture "$old" "$new" --fixture "$tiny"
  rm "$tiny/escape"
  printf 'touch "%s"\n' "$work/touched" > "$old/env.sh"
  connection_reject configuration base "$old" "$new"
  assert_eq no "$(if [ -e "$work/touched" ]; then echo yes; else echo no; fi)" "never source checkout config"
  rm "$old/env.sh"

  # Force failures in a staged copy only. No real installation is modified.
  cat > "$old/scripts/memovault.sh" <<'BAD'
#!/usr/bin/env bash
if [ "$1" = --version ]; then echo 99.0.0; exit; fi
BAD
  cat "$new/scripts/memovault.sh" >> "$old/scripts/memovault.sh"
  connection_reject version base "$old" "$new"
  cat > "$old/scripts/memovault.sh" <<'BAD'
#!/usr/bin/env bash
if [ "$1" = recall ]; then set -- "$1" "$2" "$3" "$4"; fi
BAD
  cat "$new/scripts/memovault.sh" >> "$old/scripts/memovault.sh"
  connection_reject ignored_switch base_replay "$old" "$new" --fixture "$tiny"
  cat > "$old/scripts/memovault.sh" <<'BAD'
#!/usr/bin/env bash
if [ "$1" = eval ]; then printf 'complete=1 off_pass=1 on_pass=1\n'; exit; fi
BAD
  cat "$new/scripts/memovault.sh" >> "$old/scripts/memovault.sh"
  connection_reject missing_case base_replay "$old" "$new" --fixture "$tiny"
  assert_eq "$saved" "$(connection_snapshot "$sample" "$E2E_VAULT" "$tiny")" \
    "success and failure preserve original fixture, caller ledger and snapshots"
}
connection_suite
