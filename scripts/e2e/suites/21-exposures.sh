#!/usr/bin/env bash
# Exercise the public CLI with a synthetic graph and an isolated ledger.
exposure_suite() {
  local E2E_VAULT="$E2E_ROOT/exposures" version log ranked summary before
  local ts path prefix
  version="$(cat "$E2E_REPO/VERSION")"
  log="$E2E_VAULT/.memovault/ledger.log"
  mkdir -p "$E2E_VAULT/brain/x"
  # The seed mimics a graph snippet. Spoke is reached in both directions.
  printf '%s\n' 'graph-neighbor of fake DirectionNeedle [[Spoke]] [Spoke](Spoke.md) [[Spoke]]' > "$E2E_VAULT/brain/x/Seed.md"
  printf '%s\n' '[[Seed]]' > "$E2E_VAULT/brain/x/Spoke.md"
  printf '%s\n' '[Seed](Seed.md)' > "$E2E_VAULT/brain/x/Incoming.md"

  ranked="$(e2e_mm recall --agent codex --trace X.a DirectionNeedle)"
  assert_eq 'title=Seed title=Spoke title=Incoming' \
    "$(printf '%s\n' "$ranked" | cut -d' ' -f2 | paste -sd ' ' -)" "stable candidate order and unique paths"
  assert_eq 1 "$(awk 'END {print NR}' "$log")" "one event for the entire recall"
  assert_contains "$(cat "$log")" " parent=- obs=1:codex:$version:1:foi q=DirectionNeedle " "ordered origins before query"
  before="$(cksum "$log")"
  assert_exit_nonzero "invalid agent" e2e_mm recall DirectionNeedle --agent 'bad:name'
  assert_exit_nonzero "duplicate agent" e2e_mm recall --agent codex DirectionNeedle --agent cursor
  assert_exit_nonzero "missing agent" e2e_mm recall DirectionNeedle --agent
  assert_eq "$before" "$(cksum "$log")" "invalid agents leave no ledger entries"

  e2e_mm read Seed --trace X.a >/dev/null
  e2e_mm read Seed --trace X.a >/dev/null
  e2e_mm cite Spoke --trace X.a >/dev/null
  e2e_mm cite Incoming --trace X.a >/dev/null
  summary="$(e2e_mm health)"
  check_metrics "$summary" exposures_7d=3 tracked_exposures_7d=3 read_exposures_7d=1 cite_exposures_7d=2 \
    tracked_read_hits_7d=1 tracked_cite_hits_7d=1 read_7d=2 cite_7d=2 shared_paths_7d=-1 \
    exposure_read_rate=33 exposure_citation_rate=66 rank_1_read_exposures_7d=1 rank_2_cite_exposures_7d=1 \
    origin_fulltext_read_exposures_7d=1 origin_outgoing_cite_exposures_7d=1 origin_incoming_cite_exposures_7d=1
  assert_eq "$ranked" "$(e2e_mm recall DirectionNeedle)" "agent and trace leave public results unchanged"
  assert_contains "$(tail -1 "$log")" " obs=1:unknown:$version:1:foi " "missing agent is unknown"
  check_metrics "$(e2e_mm stats)" exposures_7d=6 tracked_exposures_7d=3 \
    origin_fulltext_exposures_7d=2 origin_outgoing_exposures_7d=2 origin_incoming_exposures_7d=2 \
    rank_1_exposures_7d=2 rank_2_exposures_7d=2 rank_3_exposures_7d=2 \
    agent_codex_recall_7d=1 agent_unknown_recall_7d=1 shared_paths_7d=-1
  e2e_mm recall DirectionNeedle --agent cursor --trace Y.a >/dev/null
  e2e_mm cite Spoke --trace Y.a >/dev/null
  summary="$(e2e_mm health)"
  check_metrics "$summary" agent_cursor_recall_7d=1 shared_paths_7d=1
  case "$summary" in
    *DirectionNeedle*|*Seed*|*Spoke*|*Incoming*|*brain/x/*|*X.a*|*Y.a*|*627261696e2f*)
      e2e_fail "raw query, trace or candidate disclosed in health" ;;
  esac

  assert_eq "$(printf '%s\n' "$ranked" | head -2)" "$(e2e_mm recall DirectionNeedle --limit 2)" "limit truncates final order"
  assert_contains "$(tail -1 "$log")" " obs=1:unknown:$version:1:fo " "origins stop at the limit"
  assert_eq "$(printf '%s\n' "$ranked" | head -1)" "$(e2e_mm recall DirectionNeedle --no-graph)" "graph disabled"
  assert_contains "$(tail -1 "$log")" " obs=1:unknown:$version:0:f " "full text only"
  assert_eq '' "$(e2e_mm recall NoDirectionSeed)" "no graph expansion without a seed"
  assert_contains "$(tail -1 "$log")" " obs=1:unknown:$version:1:- " "empty origin vector"
  check_metrics "$(e2e_mm health)" exposures_7d=12 tracked_exposures_7d=6 miss_7d=1 \
    graph_enabled_7d=5 graph_disabled_7d=1 graph_unknown_7d=0 version_unknown_7d=0

  local limit displayed expected vector code count row
  for limit in 1 2 5; do
    case "$limit" in 1) code=f ;; 2) code=fo ;; 5) code=foi ;; esac
    count="${#code}"
    expected="$(printf '%s\n' "$ranked" | head -n "$limit" | cut -d' ' -f1 | cut -d= -f2)"
    displayed="$(e2e_mm recall --json DirectionNeedle --limit "$limit" --trace "L.$limit" | sed -n 's/.*"path":"\([^"]*\)".*/\1/p')"
    assert_eq "$expected" "$displayed" "JSON paths match text at limit $limit"
    vector="$(while IFS= read -r path; do
      printf '%s' "$path" | od -An -v -tx1 | tr -d '[:space:]'
      printf '\n'
    done <<< "$expected" | paste -sd , -)"
    row="$(tail -1 "$log")"
    assert_contains "$row" " paths=$vector " "exact traced paths at limit $limit"
    assert_contains "$row" " obs=1:unknown:$version:1:$code " "source sequence at limit $limit"
    assert_contains "$row" " hits=$count " "hit count at limit $limit"
  done

  # Broken optional metadata must not destroy independent path evidence.
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  path=627261696e2f782f536565642e6d64
  prefix="paths=$path qv=1 key=71 parent=-"
  cat > "$log" <<EOF
ts=$ts event=recall trace_v=1 trace=Z.a $prefix obs=2:codex:$version:1:f q=q token_n=1 hits=1 top=Seed
ts=$ts event=recall trace_v=1 trace=Z.b $prefix obs=1:codex:$version:1:fo q=q token_n=1 hits=1 top=Seed
ts=$ts event=recall trace_v=1 trace=Z.c $prefix q=q token_n=1 hits=1 top=Seed
ts=$ts event=recall trace_v=1 trace=Z.d $prefix q=q obs=1:cursor:$version:1:f token_n=1 hits=1 top=Seed
ts=$ts event=read trace_v=1 trace=Z.b path=$path title=Seed kind=atom
ts=$ts event=cite trace_v=1 trace=Z.d path=$path title=Seed kind=atom
EOF
  check_metrics "$(e2e_mm health)" exposures_7d=4 tracked_exposures_7d=4 origin_unknown_exposures_7d=4 \
    read_exposures_7d=1 cite_exposures_7d=1 tracked_hits_7d=4 rank_unknown_exposures_7d=4 \
    agent_unknown_recall_7d=3 agent_codex_recall_7d=1 version_unknown_7d=3 graph_unknown_7d=3
}
exposure_suite

identity_exposure_suite() {
  local E2E_VAULT="$E2E_ROOT/identity-exposure" dir
  dir="$E2E_VAULT/brain/x"
  mkdir -p "$dir"
  printf '%s\n' --- 'title: Runbook: Restore' --- Original > "$dir/Restore.md"
  printf '%s\n' 'CollisionNeedle [[Restore]]' > "$dir/Runbook - Restore.md"
  e2e_mm recall CollisionNeedle --trace R.a >/dev/null
  e2e_mm cite 'Runbook: Restore' --trace R.a >/dev/null
  check_metrics "$(e2e_mm health)" origin_outgoing_cite_exposures_7d=1 origin_fulltext_cite_exposures_7d=0
  printf '%s\n' --- 'title: Restore' --- Other > "$dir/Other.md"
  e2e_mm recall CollisionNeedle --trace R.b >/dev/null
  e2e_mm cite Restore --trace R.b >/dev/null
  check_metrics "$(e2e_mm health)" tracked_cite_hits_7d=1 cite_7d=2
}
identity_exposure_suite

# Check both sides of a slot exchange, including the displaced sixth path.
balanced_exposure_suite() {
  local E2E_VAULT="$E2E_ROOT/balanced" text json log out before names name i=0
  cp -R "$HERE/fixtures/ranking" "$E2E_VAULT"
  log="$E2E_VAULT/.memovault/ledger.log"
  names='Entrance A B C Reverse D'
  text="$(e2e_mm recall GatewayTest77 --limit 10 --trace Swap.a)"
  assert_eq "$names" "$(printf '%s\n' "$text" | cut -d' ' -f2 | cut -d= -f2 | paste -sd ' ' -)" "public swap order"
  json="$(e2e_mm recall --json GatewayTest77 --limit 10 --trace Swap.b)"
  assert_eq "$(printf '%s\n' "$text" | cut -d' ' -f1 | cut -d= -f2)" \
    "$(printf '%s\n' "$json" | sed -n 's/.*"path":"\([^"]*\)".*/\1/p')" "JSON swap order"
  assert_eq 2 "$(grep -c ':1:foooio ' "$log")" "final vector in both events"
  e2e_mm read Reverse --trace Swap.a >/dev/null
  e2e_mm cite D --trace Swap.b >/dev/null
  assert_eq 4 "$(awk 'END {print NR}' "$log")" "no extra ranking events"
  check_metrics "$(e2e_mm health)" origin_incoming_read_exposures_7d=1 origin_outgoing_cite_exposures_7d=1 \
    rank_5_read_exposures_7d=1 rank_6_cite_exposures_7d=1
  before="$(cksum "$log")"
  for name in $names; do
    i=$((i+1))
    printf 'p%d\tGatewayTest77\tpath:brain/lab/%s.md\n' "$i" "$name"
  done > "$E2E_VAULT/cases.tsv"
  out="$(e2e_mm eval --fixture "$E2E_VAULT" --limit 10)"
  for i in 1 2 3 4 5 6; do
    assert_contains "$out" "case=p$i hit=1 rank=$i" "eval swap position $i"
  done
  assert_eq "$before" "$(cksum "$log")" "evaluation never records exposures"
}
balanced_exposure_suite

explained_recall_suite() {
  local E2E_VAULT="$E2E_ROOT/explained-recall" log dir ranked plain out full graph
  cp -R "$HERE/fixtures/ranking" "$E2E_VAULT"
  dir="$E2E_VAULT/brain/lab"
  log="$E2E_VAULT/.memovault/ledger.log"
  plain="$(e2e_mm recall --json GatewayTest77)"
  ranked="$(e2e_mm recall --json --explain GatewayTest77 --trace Detail.a)"
  assert_eq "$plain" "$(printf '%s\n' "$ranked" | sed 's/,"origin":.*/}/')" "explanations leave ranked payload unchanged"
  assert_contains "$(tail -1 "$log")" ':1:foooi ' "post-swap attribution"
  assert_contains "$(printf '%s\n' "$ranked" | tail -1)" '"origin":"incoming","hops":1,"evidence":[{"via":"brain/lab/Entrance.md"' "final reverse slot"
  assert_eq 2 "$(grep -c 'event=recall ' "$log")" "one event per recall"
  assert_eq "$(printf '%s\n' "$ranked" | head -1)" "$(e2e_mm recall --json --explain --no-graph GatewayTest77)" "zero hops without a graph"
  printf '%s\n' 'TeamToken [[Two]]' '- supports | [[Joint]] | Trial one.' > "$dir/One.md"
  printf '%s\n' 'TeamToken' '- requires | [[Joint]] | Step two.' > "$dir/Two.md"
  printf '%s\n' '- contradicts | [[One]] | Later observation.' > "$dir/Joint.md"
  printf '%s\n' --- 'kind: raw' --- 'TeamToken [[Joint]]' > "$dir/Hidden.md"
  printf '%s\n' '[[Joint]]' > "$dir/Unmatched.md"
  out="$(e2e_mm recall --json --explain TeamToken)"
  full="$(printf '%s\n' "$out" | grep '"origin":"fulltext"')"
  graph="$(printf '%s\n' "$out" | grep '"origin":"outgoing"')"
  assert_eq 2 "$(printf '%s\n' "$full" | grep -c '"hops":0,"evidence":\[\]')" "text hits borrow no graph reasons"
  assert_eq 3 "$(printf '%s\n' "$graph" | awk -F '"via":' '{print NF-1}')" "two seeds and mutual direction retained"
  assert_contains "$graph" '"direction":"incoming","from":"brain/lab/Joint.md","to":"brain/lab/One.md"' "original reverse authorship"
  assert_contains "$graph" '"via":"brain/lab/Two.md","direction":"outgoing"' "second supporting seed"
  case "$out" in
    *Hidden*|*Unmatched*|*'"conflict":true'*) e2e_fail "unrelated or inverted evidence" ;;
    *) e2e_pass "only eligible supporting pairs" ;;
  esac
}
explained_recall_suite
