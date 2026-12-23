#!/usr/bin/env bash
# A separate process measures each recall. Setup, verification and reporting
# are outside the timed interval. All state belongs to the benchmark subshell.

mm_bench_ring() {
  local dir="$1" size="$2" i=0 body
  mkdir -p "$dir" || return 1
  while [ "$i" -lt "$size" ]; do
    body=ordinary
    [ "$i" != 0 ] || body=BenchmarkSingleSeed
    printf '%s\n' --- "title: Node$i" 'kind: atom' --- "$body [[Node$(((i+1)%size))]]" > "$dir/Node$i.md" || return 1
    i=$((i+1))
  done
}

mm_bench_sample() {
  local scenario="$1" graph="$2" query=BenchmarkZeroSeed expected=0
  local TIMEFORMAT='%3R' elapsed pattern='^[0-9]+[.][0-9][0-9][0-9]$'
  if [ "$scenario" = single_seed ]; then
    query=BenchmarkSingleSeed
    if [ "$graph" = on ]; then expected=3; else expected=1; fi
  fi
  set -- recall "$query" --limit 5
  [ "$graph" = on ] || set -- "$@" --no-graph
  {
    time env -i PATH="$PATH" LC_ALL=C HOME="$bench_root/home" TMPDIR="$bench_root/tmp" \
      AGENT_MEMO_VAULT="$bench_root/vault" "$bench_root/scripts/memovault.sh" "$@" \
      > "$bench_root/result" 2> "$bench_root/errors"
  } 2> "$bench_root/timer" || return 1
  IFS= read -r elapsed < "$bench_root/timer" || return 1
  [[ "$elapsed" =~ $pattern ]] || return 1
  [ "$(awk '/^path=/{n++} END {print n+0}' "$bench_root/result")" = "$expected" ] || return 1
  printf '%d\n' "$((10#${elapsed%.*} * 1000 + 10#${elapsed#*.}))"
}

# Each file has one row per measured attempt. A failed run never adds a zero.
mm_bench_summary() {
  local file="$1" warmups="$2"
  sort -n "$file" | awk -v warmups="$warmups" '
    /^[0-9]+$/ {sample[++n]=$1}
    END {
      ok = (warmups==1 && n>=20 && NR==n)
      printf "warmups=%d samples=%d failures=%d ", warmups, n, NR-n
      if (!ok) {print "p50_ms=unavailable p95_ms=unavailable"; exit 1}
      printf "p50_ms=%d p95_ms=%d\n", sample[int((n*50+99)/100)], sample[int((n*95+99)/100)]
    }'
}

mm_bench() (
  [ "$#" = 2 ] && [ "$1" = --size ] || mm_die "usage: bench --size 100|500|1000"
  case "$2" in 100|500|1000) ;; *) mm_die "usage: bench --size 100|500|1000" ;; esac
  local size="$2" platform backend scenario graph order file warmup round status=0
  export LC_ALL=C TMPDIR=/tmp
  unset CDPATH
  umask 077
  bench_root="$(mktemp -d /tmp/memovault-bench.XXXXXXXX)" || return 1
  trap 'rm -rf "$bench_root"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 129' HUP
  # Stage only the runtime. In particular, never copy or source env.sh.
  mkdir -p "$bench_root"/{home,tmp,scripts/lib} &&
    cp "$MM_ROOT"/lib/*.{sh,awk} "$bench_root/scripts/lib/" &&
    cp "$MM_ROOT/memovault.sh" "$bench_root/scripts/" &&
    cp "$MM_SOURCE/VERSION" "$bench_root/" &&
    mm_bench_ring "$bench_root/vault/brain/bench" "$size" &&
    cd -P "$bench_root" || return 1
  bench_root="$PWD"
  if [ -f "$MM_SOURCE/install/lib/resolve.sh" ]; then
    mkdir -p "$bench_root/install/lib" &&
      cp "$MM_SOURCE/install/lib/resolve.sh" "$bench_root/install/lib/" || return 1
  fi
  platform="$(uname -s)" || return 1
  backend="$(mm_detect_search)"
  for scenario in zero_seed single_seed; do
    for ((round=0; round<=20; round++)); do
      if ((round % 2)); then order='off on'; else order='on off'; fi
      for graph in $order; do
        file="$bench_root/$scenario-$graph"
        if [ "$round" = 0 ]; then
          if mm_bench_sample "$scenario" "$graph" >/dev/null; then warmup=1; else warmup=0; fi
          printf '%s\n' "$warmup" > "$file.warmup" || return 1
        else
          mm_bench_sample "$scenario" "$graph" >> "$file" || printf 'failed\n' >> "$file" || return 1
        fi
      done
    done
    for graph in on off; do
      file="$bench_root/$scenario-$graph"
      IFS= read -r warmup < "$file.warmup" || return 1
      printf 'platform=%s backend=%s size=%s scenario=%s graph=%s ' "$platform" "$backend" "$size" "$scenario" "$graph"
      mm_bench_summary "$file" "$warmup" || status=1
    done
  done
  exit "$status"
)
