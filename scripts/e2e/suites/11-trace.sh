#!/usr/bin/env bash
# Public CLI and mixed-ledger checks, using the fixed clock from 06-obs.
check_metrics() {
  local output="$1" expected
  shift
  for expected in "$@"; do
    if printf '%s\n' "$output" | grep -Fx "$expected" >/dev/null; then
      e2e_pass "metric $expected"
    else
      e2e_fail "metric $expected" "$(printf '%s\n' "$output" | grep "^${expected%%=*}=")"
    fi
  done
}

old_vault="$E2E_VAULT"
E2E_VAULT="$E2E_ROOT/trace"
title='A, B_中文 trace=F.1'
pa="$(e2e_mm new x "$title" --kind atom --body UniqueTrace)"
pb="$(e2e_mm new y 'Other' --kind atom --body UniqueTrace)"
log="$E2E_VAULT/.memovault/ledger.log"
legacy="$(e2e_mm recall UniqueTrace)"
check_metrics "$(e2e_mm health)" trace_coverage_rate=0 read_conversion_rate=-1 cite_conversion_rate=-1
assert_eq "$legacy" "$(e2e_mm recall --trace T.a UniqueTrace)" "trace preserves recall stdout"
e2e_mm recall UniqueTrace --trace U.a >/dev/null
e2e_mm read "$pa" --trace T.a >/dev/null
e2e_mm read "$pa" --trace U.a >/dev/null
e2e_mm read "$pb" --trace T.a >/dev/null
e2e_mm cite "$pa" --trace T.a >/dev/null
e2e_mm cite "$pb" --trace T.a >/dev/null
e2e_mm cite "$pa" --trace T.a >/dev/null
e2e_mm recall UniqueTrace --trace T.b >/dev/null
assert_eq "cited=$title" "$(e2e_mm cite "$title" --trace T.b)" "direct citation by unique title"
e2e_mm recall UniqueTrace --trace U.b >/dev/null
e2e_mm recall NothingLikeThis --trace T.c >/dev/null
for command in health stats; do
  check_metrics "$(e2e_mm "$command")" recall_7d=6 recall_hits_7d=5 read_7d=3 cite_7d=4 use_rate=66 \
    tracked_hits_7d=4 untracked_hits_7d=1 tracked_read_hits_7d=2 tracked_cite_hits_7d=2 \
    trace_coverage_rate=80 read_conversion_rate=50 cite_conversion_rate=50
done

before="$(cksum "$log")"
assert_exit_nonzero "missing ID" e2e_mm recall q --trace
assert_exit_nonzero "invalid ID" e2e_mm read "$pa" --trace 'a.ä'
assert_exit_nonzero "empty ID" e2e_mm cite "$pa" --trace ''
assert_exit_nonzero "duplicate option" e2e_mm recall --trace A.b q --trace A.c
assert_exit_nonzero "missing file" e2e_mm read Absent --trace T.a
assert_eq "$before" "$(cksum "$log")" "invalid input does not log"

: > "$log"
e2e_mm new z "$title" --body UniqueTrace >/dev/null
first="$(e2e_mm recall UniqueTrace --limit 1 --trace A.1)"
e2e_mm read "$title" --trace A.1 >/dev/null
e2e_mm cite "$title" --trace A.1 >/dev/null
case "$first" in *"path=$pa "*) excluded="$pb" ;; *) excluded="$pa" ;; esac
e2e_mm cite "$excluded" --trace A.1 >/dev/null
e2e_mm cite Missing --trace A.1 >/dev/null
e2e_mm new x Private --kind raw --body UniqueTrace >/dev/null
e2e_mm cite Private --trace A.1 >/dev/null
e2e_mm cite "$pa" >/dev/null
e2e_mm recall UniqueTrace --trace B.1 >/dev/null
e2e_mm read "$pa" --trace B.1 >/dev/null
e2e_mm recall UniqueTrace --trace B.1 >/dev/null
check_metrics "$(e2e_mm health)" tracked_hits_7d=1 untracked_hits_7d=2 tracked_read_hits_7d=0 tracked_cite_hits_7d=0
e2e_mm recall UniqueTrace --trace C.1 >/dev/null
e2e_mm cite "$pa" --trace C.1 >/dev/null
check_metrics "$(e2e_mm health)" tracked_cite_hits_7d=1
e2e_mm rename Other "Moved Other" >/dev/null
e2e_mm read "Moved Other" --trace C.1 >/dev/null
check_metrics "$(e2e_mm health)" tracked_read_hits_7d=0
if grep -F "$E2E_VAULT/" "$log" >/dev/null; then e2e_fail "absolute path leaked"; fi

# Same-second ordering, both edges, a reversed timestamp and a damaged row.
hex=627261696e2f782f612e6d64
at='ts=2026-11-25T08:00:00Z'
edge='ts=2026-11-18T08:00:00Z'
hit="paths=$hex q=q token_n=1 hits=1 top=x"
cat > "$log" <<EOF
$edge event=recall trace_v=1 trace=L.a $hit
$at event=read trace_v=1 trace=L.a path=$hex title=x kind=atom
$at event=cite trace_v=1 trace=R.a path=$hex title=x kind=atom
$at event=recall trace_v=1 trace=R.a $hit
ts=2026-11-25T07:59:59Z event=cite trace_v=1 trace=R.a path=$hex title=x kind=atom
$at event=read trace_v=1 trace=R.a path=$hex title=x kind=atom
$at event=recall trace_v=1 trace=R.b paths=bad q=q token_n=1 hits=1 top=x
$at event=cite title=x trace_v=1 trace=R.a path=$hex kind=atom
ts=2026-11-25T08:00:01Z event=cite trace_v=1 trace=R.a path=$hex title=x kind=atom
EOF
check_metrics "$(E2E_REAL_DATE="$(command -v date)" PATH="$clock_bin:$PATH" e2e_mm health)" tracked_hits_7d=1 untracked_hits_7d=1 \
  tracked_read_hits_7d=1 tracked_cite_hits_7d=0
: > "$log"
check_metrics "$(e2e_mm health)" trace_coverage_rate=-1 read_conversion_rate=-1 cite_conversion_rate=-1
legacy="$(e2e_mm recall UniqueTrace --limit 2)"
mv "$log" "$log.saved"
mkdir "$log"
assert_eq "$legacy" "$(e2e_mm recall UniqueTrace --limit 2 --trace D.1 2>/dev/null)" "ledger failure preserves results"
E2E_VAULT="$old_vault"
