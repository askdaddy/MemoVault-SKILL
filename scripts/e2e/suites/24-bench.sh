#!/usr/bin/env bash
# A synthetic helper keeps this suite independent of machine speed.
bench_suite() {
  local E2E_VAULT="$E2E_ROOT/bench-caller" fake="$E2E_ROOT/bench-code"
  local samples="$E2E_ROOT/bench-times" summary rc i
  mkdir -p "$E2E_VAULT" "$fake/scripts/lib"
  assert_exit_nonzero "unsupported bench size" e2e_mm bench --size 101
  assert_exit_nonzero "bench requires a size" e2e_mm bench
  . "$E2E_REPO/scripts/lib/bench.sh"
  for ((i=20; i>0; i--)); do printf '%d\n' "$i"; done > "$samples"
  assert_eq 'warmups=1 samples=20 failures=0 p50_ms=10 p95_ms=19' \
    "$(mm_bench_summary "$samples" 1)" "nearest ranks for 1..20 ms"
  assert_exit_nonzero "failed warmup invalidates report" mm_bench_summary "$samples" 0
  printf 'failed\n1\n2\n' > "$samples"
  rc=0
  summary="$(mm_bench_summary "$samples" 1)" || rc=$?
  assert_eq 1 "$rc" "insufficient samples return failure"
  assert_eq 'warmups=1 samples=2 failures=1 p50_ms=unavailable p95_ms=unavailable' \
    "$summary" "failed calls are excluded from the distribution"

  cp "$E2E_REPO/VERSION" "$fake/"
  cp "$E2E_REPO/scripts/lib/bench.sh" "$fake/scripts/lib/"
  : > "$fake/scripts/lib/stub.awk"
  printf 'exit 99\n' > "$fake/env.sh"
  cat > "$fake/scripts/memovault.sh" <<'HELPER'
#!/usr/bin/env bash
set -uo pipefail
[ ! -f "$PWD/env.sh" ] && [ "$HOME" = "$PWD/home" ] && [ "$TMPDIR" = "$PWD/tmp" ] &&
  [ "$AGENT_MEMO_VAULT" = "$PWD/vault" ] && [ -z "${BENCH_CALLER:-}" ] || exit 1
[ "$1" = recall ] && [ "$3" = --limit ] && [ "$4" = 5 ] || exit 1
dir="$AGENT_MEMO_VAULT/brain/bench"
set -- "$2" "${5:-}" "$dir"/*.md
[ "$#" = 102 ] && [[ "$(cat "$dir/Node99.md")" = *'[[Node0]]'* ]] || exit 1
case "$1" in
  BenchmarkZeroSeed) ;;
  BenchmarkSingleSeed)
    printf 'path=brain/bench/Node0.md\n'
    if [ "$2" != --no-graph ]; then printf 'path=brain/bench/Node1.md\npath=brain/bench/Node99.md\n'; fi ;;
  *) exit 1 ;;
esac
HELPER
  chmod +x "$fake/scripts/memovault.sh"
  rc=0
  summary="$(
    mm_detect_search() { printf grep; }
    MM_ROOT="$fake/scripts" MM_SOURCE="$fake" TMPDIR="$E2E_VAULT" AGENT_MEMO_VAULT="$E2E_VAULT" \
      BENCH_CALLER=yes mm_bench --size 100
  )" || rc=$?
  assert_eq 0 "$rc" "isolated helpers validate the directed ring"
  assert_eq 4 "$(printf '%s\n' "$summary" | grep -c 'warmups=1 samples=20 failures=0 p50_ms=[0-9][0-9]* p95_ms=[0-9][0-9]*$')" \
    "all four groups have complete samples"
  assert_eq '' "$(ls -A "$E2E_VAULT")" "caller vault and TMPDIR untouched"
}
bench_suite
