#!/usr/bin/env bash
# The original fixture and extra graph cases have independent denominators.
paired_eval_suite() {
  local data="$E2E_ROOT/paired" out rc before side single selected name
  local log="$E2E_VAULT/.memovault/ledger.log"
  before="$(cksum "$log")"
  rc=0
  out="$(e2e_mm eval --compare-graph --limit 5)" || rc=$?
  assert_eq 0 "$rc" "paired graph threshold"
  assert_eq 20 "$(printf '%s\n' "$out" | awk '/^case=/{n++}END{print n+0}')" "all paired IDs"
  assert_eq "$(cut -f1 "$E2E_REPO/scripts/e2e/fixtures/eval-memory/cases.tsv")" \
    "$(printf '%s\n' "$out" | awk '/^case=/{print substr($1,6)}')" "exact paired IDs"
  assert_contains "$out" 'cases=20 positives=17 no_answer=3' "original denominators"
  assert_contains "$out" 'distinct_conflicts=0' "no conflicting ranks"
  assert_contains "$out" 'case=c2 off_hit=0 off_rank=0 on_hit=1 on_rank=2' "gained by title"
  assert_contains "$out" 'case=graph1 off_hit=0 off_rank=0 on_hit=1 on_rank=2' "gained by path"
  assert_contains "$out" 'gained=2 lost=0 improved=0 declined=0 unchanged=15 neither=0' "positive changes"
  assert_contains "$out" 'distinct=16 unresolved=0 distinct_gained=1' "one independent gain"
  assert_contains "$out" 'mode=off hits=15 hit_at_k=88 top1_hits=11 top5_hits=15 false_returns=1' "off metrics"
  assert_contains "$out" 'mode=on hits=17 hit_at_k=100 top1_hits=11 top5_hits=17 false_returns=1' "on metrics"
  assert_contains "$out" 'false_returns_delta=0' "no-answer change"
  assert_contains "$out" 'complete=1 off_pass=1 on_pass=1' "successful complete run"
  for side in off on; do
    if [ "$side" = off ]; then
      single="${eval_no_graph:-$(e2e_mm eval --no-graph --limit 5)}"
      selected="$(printf '%s\n' "$out" | awk '/^case=/{print $1,$2,$3}' | sed 's/ off_/ /g')"
    else
      single="${ev:-$(e2e_mm eval --limit 5)}"
      selected="$(printf '%s\n' "$out" | awk '/^case=/{print $1,$4,$5}' | sed 's/ on_/ /g')"
    fi
    assert_eq "$(printf '%s\n' "$single" | awk '/^case=/{print $1,$2,$3}')" "$selected" "pair matches $side replay"
  done
  # Suite 08 checks the ordinary limit-one gate. Replay the same fixture as a pair.
  rc=0
  out="$(e2e_mm eval --compare-graph --limit 1)" || rc=$?
  assert_eq 1 "$rc" "default paired top one threshold"
  assert_contains "$out" 'mode=off hits=11 hit_at_k=64 top1_hits=11 top5_hits=15 false_returns=1' "off below threshold"
  assert_eq 20 "$(printf '%s\n' "$out" | grep -c '^case=')" "complete low scores keep every case"
  assert_contains "$out" 'mode=on hits=11 hit_at_k=64 top1_hits=11 top5_hits=17' "graph-on scores below threshold"
  assert_contains "$out" 'complete=1 off_pass=0 on_pass=0' "complete default pair below threshold"
  mkdir -p "$data/brain/x" "$data/brain/y" "$data/bin"
  printf 'EdgeToken [[Spoke]]\n' > "$data/brain/x/Hub.md"
  printf 'elsewhere\n' > "$data/brain/x/Spoke.md"
  printf '[Hub](../x/Hub.md)\n' > "$data/brain/y/Incoming.md"
  for name in A B C D E; do printf 'RankToken\n' > "$data/brain/x/$name.md"; done
  printf '[[Extra]]\n' >> "$data/brain/x/A.md"
  printf '%s\n' --- 'heat: evergreen' --- > "$data/brain/x/Extra.md"
  printf 'out\tEdgeToken\tSpoke\nin\tEdgeToken\tpath:brain/y/Incoming.md\nfall\tRankToken\tB\ndrop\tRankToken\tE\nweak\tEdgeToken\t-\n' > "$data/cases.tsv"
  rc=0
  out="$(e2e_mm eval --compare-graph --fixture "$data")" || rc=$?
  assert_eq 1 "$rc" "threshold failure"
  assert_contains "$out" 'complete=1 off_pass=0 on_pass=0' "below-threshold comparison still complete"
  assert_contains "$out" 'case=out off_hit=0 off_rank=0 on_hit=1 on_rank=2' "outgoing edge"
  assert_contains "$out" 'case=in off_hit=0 off_rank=0 on_hit=1 on_rank=3' "cross-domain backlink"
  assert_contains "$out" 'distinct_gained=2' "same query with different targets"
  assert_contains "$out" 'case=fall off_hit=1 off_rank=2 on_hit=1 on_rank=3' "rank decline"
  assert_contains "$out" 'case=drop off_hit=1 off_rank=5 on_hit=0 on_rank=0' "fell out of top five"
  assert_contains "$out" 'case=weak off_hit=0 off_rank=0 on_hit=0 on_rank=0' "false return on both sides"
  printf 'only\tEdgeToken\tSpoke\n' > "$data/cases.tsv"
  rc=0
  out="$(e2e_mm eval --compare-graph --fixture "$data" --limit 1)" || rc=$?
  assert_eq 1 "$rc" "paired top one threshold"
  assert_contains "$out" 'mode=on hits=0 hit_at_k=0 top1_hits=0 top5_hits=1' "top five independent of limit"
  # No candidates in the first pass. A broken second pass is an error.
  printf '%s\n' '#!/usr/bin/env bash' 'if [ -e "$PAIRED_MARK" ]; then exit 2; fi' ': > "$PAIRED_MARK"' 'exit 1' > "$data/bin/rg"
  chmod +x "$data/bin/rg"
  rc=0
  out="$(PATH="$data/bin:$PATH" PAIRED_MARK="$data/mark" e2e_mm eval --compare-graph --fixture "$data" 2>/dev/null)" || rc=$?
  assert_eq 2 "$rc" "one-sided failure"
  assert_eq "" "$out" "no partial evaluation"
  rc=0
  out="$(e2e_mm eval --compare-graph --no-graph 2>/dev/null)" || rc=$?
  assert_eq 2 "$rc" "graph option conflict"
  printf 'missing\tquery\n' > "$data/cases.tsv"
  rc=0
  out="$(e2e_mm eval --fixture "$data" --compare-graph 2>/dev/null)" || rc=$?
  assert_eq 2 "$rc" "malformed fixture"
  assert_eq "" "$out" "malformed cases cannot produce a report"
  printf 'only\tEdgeToken\tSpoke\n' > "$data/cases.tsv"
  rc=0
  out="$(PATH="$data/bin:$PATH" PAIRED_MARK="$data/mark" e2e_mm eval --compare-graph --fixture "$data" 2>/dev/null)" || rc=$?
  assert_eq 2 "$rc" "first backend failure"
  assert_eq "" "$out" "no report on first backend failure"
  assert_exit_nonzero "ordinary backend failure" env AGENT_MEMO_VAULT="$E2E_VAULT" PATH="$data/bin:$PATH" \
    PAIRED_MARK="$data/mark" "$E2E_MM" eval --fixture "$data"
  paired_many_matches
  paired_target_identity
  # A deterministic fixture cannot produce inconsistent ranks. Inject scored rows.
  printf 'brain/x/A.md\tA\n' > "$data/display"
  out="$(
    . "$E2E_REPO/scripts/lib/eval.sh"
    printf '%b\n' 'a\t1\tA\t0\t0\t0' 'b\t1\tpath:brain/x/A.md\t0\t0\t0' \
      'a\t1\tA\t1\t2\t2' 'b\t1\tpath:brain/x/A.md\t1\t3\t3' | mm_eval_summary "$data/display"
  )"
  assert_contains "$out" "distinct=0 unresolved=0 distinct_gained=0" "conflicting ranks exclude group"
  assert_contains "$out" "distinct_conflicts=1" "count conflicting group once"
  assert_eq "$before" "$(cksum "$log")" "paired eval preserves caller ledger"
}
# A first-match reader must handle more output than a pipe buffer.
paired_many_matches() {
  local data="$E2E_ROOT/many-matches" rc=0 out
  mkdir -p "$data/brain/x"
  awk 'BEGIN {for (i=0;i<20000;i++) print "Token"}' > "$data/brain/x/Many.md"
  printf 'many\tToken\tMany\n' > "$data/cases.tsv"
  out="$(e2e_mm eval --fixture "$data")" || rc=$?
  assert_eq 0 "$rc" "many matches in ordinary evaluation"
  assert_contains "$out" 'case=many hit=1 rank=1' "many matches first rank"
  assert_contains "$out" 'hit_at_k=100 cases=1 hits=1' "many matches complete summary"
  rc=0
  out="$(e2e_mm eval --compare-graph --fixture "$data")" || rc=$?
  assert_eq 0 "$rc" "many matches in paired evaluation"
  assert_contains "$out" 'case=many off_hit=1 off_rank=1 on_hit=1 on_rank=1' "many matches both ranks"
  assert_contains "$out" 'complete=1 off_pass=1 on_pass=1' "many matches complete pair"
}

paired_target_identity() {
  local data="$E2E_ROOT/paired-identity" rc out order
  local by_alias=$'alias\tneedle\tAlias' by_path=$'path\tneedle\tpath:brain/x/Target.md'
  mkdir -p "$data/brain/x"
  printf 'needle [[Target]]\n' > "$data/brain/x/Hub.md"
  printf '%s\n' --- 'title: Actual Title' 'aliases: [Alias]' --- elsewhere > "$data/brain/x/Target.md"
  for order in alias-first path-first; do
    if [ "$order" = alias-first ]; then
      printf '%s\n' "$by_alias" "$by_path" > "$data/cases.tsv"
    else
      printf '%s\n' "$by_path" "$by_alias" > "$data/cases.tsv"
    fi
    rc=0
    out="$(e2e_mm eval --compare-graph --fixture "$data")" || rc=$?
    assert_eq 1 "$rc" "$order below threshold"
    assert_contains "$out" 'case=alias off_hit=0 off_rank=0 on_hit=0 on_rank=0' "$order alias has no score"
    assert_contains "$out" 'case=path off_hit=0 off_rank=0 on_hit=1 on_rank=2' "$order real path gains"
    assert_contains "$out" 'gained=1 lost=0 improved=0 declined=0 unchanged=0 neither=1' "$order raw counts"
    assert_contains "$out" 'distinct=1 unresolved=1 distinct_gained=1' "$order independent gain"
  done
  printf 'title\tneedle\tActual Title\n%s\n' "$by_path" > "$data/cases.tsv"
  rc=0
  out="$(e2e_mm eval --compare-graph --fixture "$data")" || rc=$?
  assert_eq 0 "$rc" "only graph-on controls the paired gate"
  assert_contains "$out" 'complete=1 off_pass=0 on_pass=1' "off failure does not change the gate"
  assert_contains "$out" 'gained=2 lost=0' "equivalent title and path keep both scores"
  assert_contains "$out" 'distinct=1 unresolved=0 distinct_gained=1' "equivalent targets form a single gain"

  printf '%s\n' --- 'title: Duplicate' --- SharedMarker > "$data/brain/x/A.md"
  printf '%s\n' --- 'title: Duplicate' --- elsewhere > "$data/brain/x/B.md"
  printf 'stem\tneedle\tTarget\nmissing\tneedle\tAbsent\nduplicate\tSharedMarker\tDuplicate\n' > "$data/cases.tsv"
  rc=0
  out="$(e2e_mm eval --compare-graph --fixture "$data")" || rc=$?
  assert_eq 1 "$rc" "unresolved rows remain in the positive denominator"
  assert_contains "$out" 'case=duplicate off_hit=1 off_rank=1 on_hit=1 on_rank=1' "ambiguous title preserves raw score"
  assert_contains "$out" 'distinct=0 unresolved=3' "hidden stem, missing and duplicate title"

  printf '%s\n' --- 'title: 1' --- NumberMarker > "$data/brain/x/First.md"
  printf '%s\n' --- 'title: 001' --- NumberMarker > "$data/brain/x/Second.md"
  printf 'one\tNumberMarker\t1\npadded\tNumberMarker\t001\n' > "$data/cases.tsv"
  rc=0
  out="$(e2e_mm eval --compare-graph --fixture "$data")" || rc=$?
  assert_eq 0 "$rc" "literal numeric titles"
  assert_contains "$out" 'distinct=2 unresolved=0' "padded title remains distinct"
  assert_contains "$out" 'distinct_unchanged=2' "both numeric titles resolved"
}
paired_eval_suite
