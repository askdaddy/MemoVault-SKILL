#!/usr/bin/env bash
# Keep all query text synthetic. check_metrics is shared with the trace suite.
old_vault="$E2E_VAULT"
E2E_VAULT="$E2E_ROOT/misses"
assert_eq "" "$(e2e_mm misses)" "absent ledger has no ranking"
[ ! -e "$E2E_VAULT" ] || e2e_fail "misses created the vault"
e2e_mm new x First --kind atom --body TokenZ >/dev/null
log="$E2E_VAULT/.memovault/ledger.log"
: > "$log"
check_metrics "$(e2e_mm health)" miss_7d=0 miss_keys_7d=0 miss_repeat_7d=0 \
  miss_recovered_7d=0 miss_followed_unrecovered_7d=0 miss_without_followup_7d=0 \
  miss_trace_coverage_rate=-1 miss_recovery_rate=-1 miss_without_followup_rate=-1
e2e_mm recall "zzx zzy" --trace T.a >/dev/null
e2e_mm recall --trace T.b --after-miss T.a "zzx zzy" >/dev/null
e2e_mm recall --trace T.c --after-miss T.b TokenZ >/dev/null
# The final hit recovers T.b only. T.a has a failed direct retry.
check_metrics "$(e2e_mm health)" miss_tracked_7d=2 miss_recovered_7d=1 \
  miss_followed_unrecovered_7d=1 miss_without_followup_7d=0 \
  miss_trace_coverage_rate=100 miss_recovery_rate=50 miss_without_followup_rate=0
e2e_mm recall "  zzx   zzy " --trace U.a >/dev/null
e2e_mm search TokenZ --trace U.b --after-miss U.a >/dev/null
e2e_mm search NoSuchKey --trace U.c --after-miss U.a >/dev/null
e2e_mm dedupe TokenZ >/dev/null
e2e_mm new t Second --tags a,b --body content --kind atom --trace U.d --after-miss U.a >/dev/null
e2e_mm append Second 'more' --trace U.e --after-miss U.a >/dev/null
e2e_mm append Second 'last' >/dev/null
e2e_mm recall zzx_zzy --trace V.a >/dev/null
e2e_mm recall zzx_zzy --trace V.b >/dev/null
e2e_mm recall nnqx --trace X.a >/dev/null
ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf 'ts=%s event=recall q=zzx_zzy hits=0 top=\n' "$ts" "$ts" >> "$log"
printf 'ts=%s event=recall hits=0 top=\nts=%s event=recall q=bad top=\n' "$ts" "$ts" >> "$log"
note="$E2E_VAULT/brain/t/Second.md"
assert_grep '^tags: .*a.*b' "$note" "new keeps tags"
assert_grep '^more$' "$note" "append keeps content"
printf '\nzzx_zzy\n' >> "$note"
e2e_mm recall zzx_zzy --trace W.a >/dev/null
summary="$(e2e_mm health)"
check_metrics "$summary" miss_7d=9 miss_unkeyed_7d=1 miss_invalid_hits_7d=1 miss_keys_7d=4 \
  miss_repeat_keys_7d=3 miss_repeat_7d=4 miss_persistent_keys_7d=2 miss_mixed_keys_7d=1 \
  miss_single_keys_7d=1 miss_tracked_7d=6 miss_retry_7d=2 miss_retry_hit_7d=1 \
  miss_search_7d=1 miss_search_hit_7d=1 miss_new_7d=1 miss_append_7d=1 \
  miss_recovered_7d=2 miss_followed_unrecovered_7d=1 miss_without_followup_7d=3 \
  miss_trace_coverage_rate=66 miss_recovery_rate=33 miss_without_followup_rate=50 \
  search_7d=2 capture_after_miss_7d=3
case "$summary" in *zzx*|*T.a*) e2e_fail "sensitive detail in health" ;; esac
snap="$E2E_VAULT/.memovault/health-snap.log"
before="$(cksum "$snap" "$log" "$note")"
ranking="$(e2e_mm misses)"
assert_eq "$before" "$(cksum "$snap" "$log" "$note")" "ranking is read-only"
assert_eq "$(printf '%s\n' "$ranking" | head -2)" "$(e2e_mm misses --limit 2)" "ranking truncation"
assert_eq 'source=exact query="zzx zzy" misses=3 hits=0 status=persistent retry=2 retry_hit=1 search=1 search_hit=1 new=1 append=1' \
  "$(printf '%s\n' "$ranking" | head -1)" "direct follow-ups attributed to the source key"
assert_eq 'source=exact query="zzx zzy" misses=3 hits=0 status=persistent
source=exact query="zzx_zzy" misses=2 hits=1 status=mixed
source=legacy query="zzx_zzy" misses=2 hits=0 status=persistent
source=exact query="nnqx" misses=1 hits=0 status=single' \
  "$(printf '%s\n' "$ranking" | sed 's/ retry=.*//')" "rank and classify distinct keys"
assert_exit_nonzero "missing limit" e2e_mm misses --limit
assert_exit_nonzero "nonpositive limit" e2e_mm misses --limit 0
assert_exit_nonzero "fractional limit" e2e_mm misses --limit 1.5
assert_exit_nonzero "reject self" e2e_mm recall x --trace T.b --after-miss T.b
assert_exit_nonzero "reject absent child" e2e_mm search x --after-miss U.a
assert_exit_nonzero "reject other task" e2e_mm append Second nope --trace T.c --after-miss U.a
assert_exit_nonzero "reject duplicate parent" e2e_mm new x Nope --trace U.f --after-miss U.a --after-miss U.a
assert_exit_nonzero "reject existing target" e2e_mm new t Second --trace U.g --after-miss U.a
assert_exit_nonzero "reject malformed ID" e2e_mm new t Nope --trace T --after-miss T.a
assert_eq "$before" "$(cksum "$snap" "$log" "$note")" "invalid calls leave data unchanged"
[ ! -e "$E2E_VAULT/brain/x/Nope.md" ] || e2e_fail "invalid new created note"
sed 's/ parent=[^ ]*/ parent=-/g' "$log" > "$log.no-parents"
mv "$log.no-parents" "$log"
check_metrics "$(e2e_mm stats)" miss_retry_7d=0 miss_retry_hit_7d=0 miss_search_7d=0 \
  miss_search_hit_7d=0 miss_new_7d=0 miss_append_7d=0 capture_after_miss_7d=3

: > "$log"
for query in 'qq1 qq2' 'qq2 qq1' 'QQ1 qq2' 'qq1 qq2 qq2' '甲 "乙"' 'qq1_qq2' 'q=weird,xx'; do
  e2e_mm recall "$query" >/dev/null
done
e2e_mm recall $'qq1\tqq2' >/dev/null
check_metrics "$(e2e_mm health)" miss_keys_7d=7 miss_repeat_7d=1
assert_contains "$(e2e_mm misses)" 'query="甲 \"乙\""' "escaped non-ASCII query"
: > "$log"
for q in m l k j i h g f e d c b a; do
  printf 'ts=%s event=recall q=%s hits=0\n' "$ts" "$q" >> "$log"
done
ranking="$(e2e_mm misses)"
assert_eq 10 "$(printf '%s\n' "$ranking" | grep -c '^source=')" "default top ten"
assert_contains "$(printf '%s\n' "$ranking" | tail -1)" 'query="j"' "ties use byte order"

# Keep the exact key independent of old q even without a trace.
: > "$log"
e2e_mm recall "aabb ccdd" >/dev/null
e2e_mm recall "aabb_ccdd" >/dev/null
check_metrics "$(e2e_mm health)" miss_keys_7d=2 miss_repeat_7d=0 miss_tracked_7d=0 \
  miss_trace_coverage_rate=0 miss_recovery_rate=-1 miss_without_followup_rate=-1

# Unavailable, conflicting and out-of-order sources cannot confirm a follow-up.
a='ts=2026-11-25T08:00:00Z'
b='ts=2026-11-25T07:59:59Z'
r='event=recall trace_v=1'
s='event=search trace_v=1'
miss='paths= q=q token_n=1 hits=0 top='
cat > "$log" <<EOF
ts=2026-11-18T08:00:00Z $r trace=L.a $miss
$a $s trace=L.b parent=L.a q=q hits=1
$a $s trace=D.b parent=D.a q=q hits=1
$a $r trace=D.a $miss
$b $s trace=D.c parent=D.a q=q hits=1
$a $s trace=X.c parent=D.a q=q hits=1
ts=2026-11-25T08:00:01Z $s trace=D.d parent=D.a q=q hits=1
$a $r trace=C.a $miss
$a $s trace=C.b parent=C.a q=q hits=1
$a $s trace=D.e parent=D.a q=q hits=1
$a $s trace=D.e parent=D.a q=q hits=1
$a $r trace=C.a $miss
$a $r trace=H.a paths=$hex q=q token_n=1 hits=1 top=x
$a $s trace=H.b parent=H.a q=q hits=1
$a $s trace=D.g parent=D.f q=q hits=1
$a event=recall qv=1 key=broken parent=- q=bad token_n=1 hits=0 top=
$a event=recall q=x hits=-1
$a event=recall q=y hits=1.5
ts=2026-11-25T08:00:01Z $r trace=F.a $miss
EOF
check_metrics "$(E2E_REAL_DATE="$(command -v date)" PATH="$clock_bin:$PATH" e2e_mm health)" \
  miss_7d=4 miss_unkeyed_7d=1 miss_invalid_hits_7d=2 miss_search_7d=0 miss_mixed_keys_7d=1 \
  miss_tracked_7d=1 miss_recovered_7d=0 miss_followed_unrecovered_7d=0 miss_without_followup_7d=1 \
  miss_trace_coverage_rate=25 miss_recovery_rate=0 miss_without_followup_rate=100

# A malformed ID only contributes to total misses. A self-link cannot count as a retry.
cat > "$log" <<EOF
$a $r trace=A.a $miss
$a $r trace=B.b paths= qv=1 key=71 parent=B.b q=q token_n=1 hits=0 top=
$a $r trace=broken $miss
EOF
check_metrics "$(E2E_REAL_DATE="$(command -v date)" PATH="$clock_bin:$PATH" e2e_mm stats)" \
  miss_7d=3 miss_tracked_7d=2 miss_recovered_7d=0 miss_followed_unrecovered_7d=0 \
  miss_without_followup_7d=2 miss_trace_coverage_rate=66 miss_recovery_rate=0 miss_without_followup_rate=100
E2E_VAULT="$old_vault"

# Distinct follow-ups may both refer to the original failed attempt.
old_vault="$E2E_VAULT"
E2E_VAULT="$E2E_ROOT/explicit-parent"
e2e_mm new x Rescue --kind atom --body RescueToken >/dev/null
e2e_mm recall AbsentToken --trace F.a >/dev/null
e2e_mm recall RescueToken --trace F.b --after-miss F.a >/dev/null
e2e_mm search RescueToken --trace F.c --after-miss F.a >/dev/null
e2e_mm cite Rescue --trace F.b >/dev/null
e2e_mm cite Rescue --trace F.b >/dev/null
check_metrics "$(e2e_mm health)" miss_tracked_7d=1 miss_retry_hit_7d=1 miss_search_hit_7d=1 \
  miss_recovered_7d=1 miss_recovery_rate=100 cite_7d=2 read_7d=0 \
  tracked_hits_7d=1 tracked_cite_hits_7d=1 cite_conversion_rate=100 read_conversion_rate=0

# One parent recovered twice, one failed search, one capture and one untouched.
log="$E2E_VAULT/.memovault/ledger.log"
ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
cat >> "$log" <<EOF
ts=$ts $r trace=G.a $miss
ts=$ts $s trace=G.b parent=G.a q=q hits=0
ts=$ts $r trace=I.a $miss
ts=$ts $r trace=J.a $miss
EOF
cp "$log" "$log.base"
for op in append new; do
  cp "$log.base" "$log"
  printf 'ts=%s event=capture trace_v=1 trace=I.b parent=I.a title=x kind=atom op=%s\n' "$ts" "$op" >> "$log"
  check_metrics "$(e2e_mm health)" miss_7d=4 miss_tracked_7d=4 miss_retry_hit_7d=1 \
    miss_search_7d=2 miss_search_hit_7d=1 "miss_${op}_7d=1" miss_recovered_7d=1 \
    miss_followed_unrecovered_7d=2 miss_without_followup_7d=1 \
    miss_trace_coverage_rate=100 miss_recovery_rate=25 miss_without_followup_rate=25
done
E2E_VAULT="$old_vault"

# All aggregate readers must assign the same counters to the same events.
miss_reader_metrics() {
  local json
  check_metrics "$(e2e_mm health)" "$@"
  check_metrics "$(e2e_mm stats)" "$@"
  check_metrics "$(e2e_mm observe | sed -n 's/^current\.//p')" "$@"
  json="$(e2e_mm observe --json)"
  if command -v node >/dev/null 2>&1; then
    if node -e '
      const metrics = JSON.parse(require("fs").readFileSync(0, "utf8")).current.metrics
      for (const arg of process.argv.slice(1)) {
        const [key, value] = arg.split("=")
        require("assert").strictEqual(metrics[key], Number(value), key)
      }
    ' "$@" <<< "$json"; then e2e_pass "observe JSON agrees with miss counters"
    else e2e_fail "observe JSON disagrees with miss counters"; fi
  else
    assert_contains "$json" '"metrics":{' "observe JSON has metrics"
  fi
}

miss_field_boundaries() {
  local E2E_VAULT="$E2E_ROOT/miss-boundaries" query details stamp
  local ledger="$E2E_VAULT/.memovault/ledger.log"
  mkdir -p "$E2E_VAULT/brain/x" "$E2E_VAULT/.memovault"
  printf 'OtherMarker\n' > "$E2E_VAULT/brain/x/Other.md"
  for query in $'XYZ\nhits=1' $'XYZ\rhits=1' $'XYZ\thits=1' $'XYZ\nparent=T.z\ntoken_n=5\nobs=1:codex:1.0.0:1:f\nhits=1'; do
    : > "$ledger"
    assert_eq "" "$(e2e_mm recall UnknownToken --trace T.a)" "initial query misses"
    assert_eq "" "$(e2e_mm recall "$query" --trace T.b --after-miss T.a)" "field-like query misses"
    assert_eq 2 "$(awk 'END {print NR}' "$ledger")" "one line per recall"
    miss_reader_metrics recall_7d=2 recall_hits_7d=0 tracked_hits_7d=0 exposures_7d=0 miss_7d=2 \
      miss_invalid_hits_7d=0 miss_tracked_7d=2 miss_retry_7d=1 miss_retry_hit_7d=0 miss_recovered_7d=0 \
      miss_followed_unrecovered_7d=1 miss_without_followup_7d=1 miss_trace_coverage_rate=100 \
      miss_recovery_rate=0 miss_without_followup_rate=50
    details="$(e2e_mm misses)"
    assert_contains "$details" 'query="UnknownToken" misses=1 hits=0 status=single retry=1 retry_hit=0' "failed direct retry"
    assert_contains "$details" 'hits=1" misses=1 hits=0 status=single retry=0' "literal query counted as a miss"
  done

  stamp="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  # Older writers replaced a newline with a space before the hit-shaped token.
  printf 'ts=%s event=recall qv=1 key=58595a20686974733d31 parent=- q=XYZ hits=1 token_n=2 hits=0 top=\n' \
    "$stamp" > "$ledger"
  miss_reader_metrics recall_7d=1 recall_hits_7d=0 miss_7d=1 miss_invalid_hits_7d=0
  cat > "$ledger" <<EOF
ts=$stamp event=recall q=legacy hits=0
ts=$stamp event=recall q=legacyHit hits=1
ts=$stamp event=recall q=duplicate hits=1 hits=0
ts=$stamp event=recall q=missing
ts=$stamp event=recall q=oversize hits=999999999999999999999
ts=$stamp event=recall q=invalid hits=oops
EOF
  miss_reader_metrics recall_7d=6 recall_hits_7d=1 exposures_7d=1 miss_7d=1 miss_invalid_hits_7d=4 miss_recovered_7d=0
  assert_contains "$(e2e_mm misses)" 'source=legacy query="legacy" misses=1 hits=0' "legacy row without token count or top"
}
miss_field_boundaries
