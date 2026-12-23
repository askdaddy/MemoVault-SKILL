#!/usr/bin/env bash
# Sourced by run.sh. Reuse the fixed UTC clock from suite 06.
observe_run() {
  HOME="$E2E_ROOT/observe-home" TMPDIR="$E2E_ROOT/observe-tmp" \
    E2E_REAL_DATE="$(command -v date)" PATH="$clock_bin:$PATH" e2e_mm observe "$@"
}

observe_fingerprint() {
  find "$E2E_VAULT" -print | LC_ALL=C sort
  find "$E2E_VAULT" -type f -exec cksum {} + | LC_ALL=C sort
}

observe_error() {
  local status="$1" out rc=0
  out="$(observe_run --json 2>"$E2E_ROOT/observe-error")" || rc=$?
  if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -Eq "\"status\"[[:space:]]*:[[:space:]]*\"$status\""; then
    e2e_pass "observe reports $status and fails"
  else
    e2e_fail "observe reports $status and fails" "exit $rc"
  fi
  case "$out$(cat "$E2E_ROOT/observe-error")" in
    *OutsideSecret*) e2e_fail "observe disclosed external data" ;;
  esac
}

observe_suite() {
  local E2E_VAULT="$E2E_ROOT/observe" meta log snap before plain json out rc
  local outside="$E2E_ROOT/observe-outside" hex=627261696e2f782f612e6d64
  meta="$E2E_VAULT/.memovault"
  log="$meta/ledger.log"
  snap="$meta/health-snap.log"
  mkdir -p "$E2E_ROOT/observe-home" "$E2E_ROOT/observe-tmp"
  observe_error missing
  assert_exit_nonzero "observe never creates an absent vault" test -e "$E2E_VAULT"

  mkdir -p "$meta" "$E2E_VAULT/brain/x"
  : > "$log"
  before="$(observe_fingerprint)"
  rc=0
  out="$(observe_run --json)" || rc=$?
  assert_eq 0 "$rc" "empty readable ledger succeeds"
  out="$(printf '%s' "$out" | tr -d '[:space:]')"
  assert_contains "$out" '"status":"readable"' "empty ledger is readable"
  assert_contains "$out" '"trace_coverage_rate":null' "empty denominator is unavailable"
  assert_eq "$before" "$(observe_fingerprint)" "empty ledger stays empty without a snapshot"

  # The previous hit and miss each have a child just outside their window.
  # Only the citation following the last hit in the same second is attributable.
  printf '%s\n' PrivateTitle > "$E2E_VAULT/brain/x/a.md"
  printf '%s\n' 'recall_7d=9001' > "$snap"
  cat > "$log" <<EOF
ts=2026-11-11T08:00:00Z event=recall q=Excluded token_n=1 hits=1 top=Excluded
ts=2026-11-11T08:00:01Z event=recall trace_v=1 trace=PrivateTrace.old paths=$hex qv=1 key=71 parent=- obs=1:codex:0.11.1:1:f q=PrivateQuery token_n=1 hits=1 top=PrivateTitle
ts=2026-11-18T08:00:00Z event=recall trace_v=1 trace=PrivateTrace.miss paths= qv=1 key=72 parent=- obs=1:codex:0.11.1:1:- q=PrivateMiss token_n=1 hits=0 top=
ts=2026-11-18T08:00:01Z event=cite trace_v=1 trace=PrivateTrace.old path=$hex title=PrivateTitle kind=atom
ts=2026-11-18T08:00:01Z event=recall trace_v=1 trace=PrivateTrace.retry paths=$hex qv=1 key=71 parent=PrivateTrace.miss obs=1:codex:0.11.1:1:f q=PrivateQuery token_n=1 hits=1 top=PrivateTitle
ts=2026-11-20T08:00:00Z event=recall q=LegacySecret token_n=1 hits=0 top=
ts=2026-11-25T08:00:00Z event=recall trace_v=1 trace=PrivateTrace.now paths=$hex qv=1 key=71 parent=- obs=1:codex:0.11.1:1:f q=PrivateQuery token_n=1 hits=1 top=PrivateTitle
ts=2026-11-25T08:00:00Z event=cite trace_v=1 trace=PrivateTrace.now path=$hex title=PrivateTitle kind=atom
ts=2026-11-25T08:00:01Z event=recall q=Future token_n=1 hits=1 top=Future
ts=2026-11-31T00:00:00Z event=recall q=Invalid token_n=1 hits=1 top=Invalid
EOF
  before="$(observe_fingerprint)"
  plain="$(observe_run --compare previous --group-by agent)" || e2e_fail "observe text report"
  check_metrics "$plain" current.recall_7d=3 current.recall_hits_7d=2 current.tracked_hits_7d=2 \
    current.tracked_cite_hits_7d=1 current.groups.codex.recall_7d=2 current.groups.unknown.recall_7d=1 \
    previous.recall_7d=2 previous.recall_hits_7d=1 previous.tracked_cite_hits_7d=0 \
    previous.miss_without_followup_7d=1 previous.miss_recovered_7d=0 current.miss_retry_hit_7d=0 \
    current.ranks.1.exposures_7d=2 invalid_timestamps=1 future_timestamps=1 \
    delta.recall_7d=1 delta.recall_hit_rate=16 delta.recall_hit_rate_unit=percentage_points
  json="$(observe_run --json --group-by origin --compare previous)" || e2e_fail "observe JSON report"
  case "$plain$json" in
    *Private*|*LegacySecret*|*"$hex"*|*brain/x/*|*"$E2E_VAULT"*) e2e_fail "observe disclosed sensitive detail" ;;
    *) e2e_pass "observe reports contain aggregates only" ;;
  esac
  if command -v node >/dev/null 2>&1; then
    if node -e '
      const {strictEqual: eq} = require("assert")
      const x = JSON.parse(require("fs").readFileSync(0, "utf8"))
      eq(x.schema_version, 1)
      eq(x.status, "readable")
      eq(x.observed_at, "2026-11-25T08:00:00Z")
      eq(x.invalid_timestamps, 1)
      eq(x.future_timestamps, 1)
      eq(x.current.metrics.tracked_cite_hits_7d, 1)
      eq(x.current.ranks["1"].exposures_7d, 2)
      eq(x.current.start_exclusive, x.previous.end_inclusive)
      eq(x.current.groups.fulltext.exposures_7d, 2)
      eq(x.previous.groups.fulltext.exposures_7d, 1)
      eq(x.delta.recall_7d, 1)
    ' <<< "$json"; then e2e_pass "observe JSON structure and paired counters"
    else e2e_fail "observe JSON structure and paired counters"; fi
  else
    out="$(printf '%s' "$json" | tr -d '[:space:]')"
    case "$out" in
      *'"schema_version":1,'*'"status":"readable"'*'"current":{'*'"fulltext":{'*'"previous":{'*'"delta":{'*'"recall_7d":1,'*)
        e2e_pass "observe JSON structure and paired counters" ;;
      *) e2e_fail "observe JSON structure and paired counters" ;;
    esac
  fi

  assert_exit_nonzero "reject unknown comparison" observe_run --compare latest
  assert_exit_nonzero "reject missing group" observe_run --group-by
  assert_exit_nonzero "reject unknown flag" observe_run --write
  assert_exit_nonzero "reject duplicate JSON" observe_run --json --json
  assert_exit_nonzero "reject duplicate comparisons" observe_run --compare previous --compare previous
  assert_exit_nonzero "reject duplicate groups" observe_run --group-by agent --group-by origin
  assert_eq "$before" "$(observe_fingerprint)" "observe never changes notes, ledger, snapshots or inventory"

  printf '%s\n' 'recall_7d=0' > "$snap"
  before="$(observe_fingerprint)"
  chmod 400 "$snap" "$log"
  chmod 500 "$meta" "$E2E_VAULT"
  rc=0
  out="$(TZ=America/New_York observe_run --group-by agent --compare previous)" || rc=$?
  chmod 700 "$meta" "$E2E_VAULT"
  chmod 600 "$snap" "$log"
  assert_eq 0 "$rc" "observe succeeds on a read-only vault"
  assert_eq "$plain" "$out" "observe ignores snapshots and local timezone"
  assert_eq "$before" "$(observe_fingerprint)" "read-only inventory unchanged"

  chmod 000 "$log"
  if [ ! -r "$log" ]; then observe_error unreadable; fi
  chmod 600 "$log"
  assert_eq "$before" "$(observe_fingerprint)" "unreadable ledger unchanged"
  mv "$log" "$meta/saved"
  # A non-regular ledger is unreadable even under a privileged test runner.
  mkdir "$log"
  observe_error unreadable
  rmdir "$log"
  printf '%s\n' OutsideSecret > "$outside"
  before="$(cksum "$outside" "$snap" "$meta/saved")"
  ln -s "$outside" "$log"
  observe_error unsafe
  rm "$log"
  ln "$outside" "$log"
  observe_error unsafe
  assert_eq "$before" "$(cksum "$outside" "$snap" "$meta/saved")" "observe protects external sentinel"
  observe_complete=yes
}
observe_complete=no
observe_suite
assert_eq yes "$observe_complete" "observe suite complete"
