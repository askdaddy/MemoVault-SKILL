#!/usr/bin/env bash
# Sourced by compare.sh. Check the first successful result outside the timer.
# Later samples must reproduce the same validated bytes, including the footer.
explore_bench_check() {
  local dir="$1" shape="$2" mode="$3" size="$4" out="$1/output"
  if [ "$mode" = explore ]; then
    explore_verify "$dir" brain/bench/Node0.md "$out" |
      awk -F '\t' -v shape="$shape" '
        $1=="result" && $3==1 {one++}
        $1=="result" && $3==2 {two++}
        $1=="summary" {done++; cut=$2}
        END {
          if (done!=1) exit 1
          if (shape=="dense") exit !(one==16 && two>0 && cut==1)
          if (shape=="hub") exit !(one==2 && two==20 && cut==1)
          exit !(one==2 && two==2 && cut==0)
        }'
  else
    awk -v size="$size" -v mode="$mode" -v shape="$shape" '
      !/^path=brain\/bench\/Node[0-9]+\.md title=Node[0-9]+ kind=atom heat=seedling snippet=./ {exit 1}
      {
        n=$1; sub(/^path=brain\/bench\/Node/,"",n); sub(/\.md$/,"",n); n+=0
        span=(shape=="dense" ? 8 : 1)
        if (seen[n]++ || (NR==1 && n!=0) || n>=size || (n>span && n<size-span)) exit 1
      }
      END {if (NR!=(mode=="off"?1:(shape=="dense"?5:3))) exit 1}' "$out"
  fi
}

explore_bench() (
  local size="$1" side dir help shape notes i j order round mode file elapsed ok result
  local TIMEFORMAT='%3R' status=0
  . "$here/../lib/bench.sh" && . "$here/verify-explore.sh" || exit 2
  for side in base candidate; do
    help="$(invoke "$root/$side" help)" || exit 2
    if [[ "$help" == *"  explore "* ]]; then
      : > "$root/$side/supports-explore" || exit 2
    fi
  done
  for shape in ring dense hub; do
    notes="$root/$shape/brain/bench"
    mm_bench_ring "$notes" "$size" || exit 2
    if [ "$shape" = dense ]; then
      for ((i=0;i<size;i++)); do
        for ((j=2;j<=8;j++)); do
          printf '[[Node%d]]\n' "$(((i+j)%size))"
        done >> "$notes/Node$i.md" || exit 2
      done
    elif [ "$shape" = hub ]; then
      # The first hop stays small. Only the next expansion hits the hub.
      for ((j=3;j<size;j++)); do
        printf '[[Node%d]]\n' "$j"
      done >> "$notes/Node1.md" || exit 2
    fi
    for side in base candidate; do
      dir="$root/$side"
      cp -R "$root/$shape/brain" "$dir/vault/" || exit 2
      if [ -f "$dir/supports-explore" ]; then
        scan "$dir" evidence > "$dir/graph" || exit 2
      fi
    done
    for ((round=0;round<=20;round++)); do
      order="base candidate"
      if ((round%2)); then order="candidate base"; fi
      for side in $order; do
        dir="$root/$side"
        for mode in off on explore; do
          file="$dir/$shape-$mode"
          case "$mode" in
            off) set -- recall BenchmarkSingleSeed --limit 5 --no-graph ;;
            on) set -- recall BenchmarkSingleSeed --limit 5 ;;
            explore)
              [ -f "$dir/supports-explore" ] || continue
              set -- explore brain/bench/Node0.md --hops 2 --explain ;;
          esac
          ok=0
          if { time invoke "$dir" "$@" > "$dir/output" 2>/dev/null; } 2>"$dir/time" &&
            read -r elapsed < "$dir/time" && [[ "$elapsed" =~ ^[0-9]+[.][0-9][0-9][0-9]$ ]]; then
            if [ -f "$file.checked" ]; then
              cmp -s "$file.checked" "$dir/output" && ok=1
            elif explore_bench_check "$dir" "$shape" "$mode" "$size"; then
              cp "$dir/output" "$file.checked" || exit 2
              ok=1
            fi
          fi
          if [ "$round" = 0 ]; then
            printf '%s\n' "$ok" > "$file.warmup"
          elif [ "$ok" = 1 ]; then
            printf '%d\n' "$((10#${elapsed/./}))" >> "$file"
          else
            printf 'failed\n' >> "$file"
          fi || exit 2
        done
      done
    done
    for side in base candidate; do
      dir="$root/$side"
      for mode in off on explore; do
        printf 'bench=%s platform=%s backend=%s size=%s shape=%s mode=%s ' \
          "$side" "$platform" "$backend" "$size" "$shape" "$mode"
        if [ "$mode" = explore ] && [ ! -f "$dir/supports-explore" ]; then
          printf 'status=unavailable reason=unsupported\n'
          continue
        fi
        file="$dir/$shape-$mode"
        read -r ok < "$file.warmup" || exit 2
        result="$(mm_bench_summary "$file" "$ok")" || status=1
        printf 'warmup_failures=%d %s\n' "$((1-ok))" "$result"
      done
      mv "$dir/vault" "$dir/$shape" && mkdir "$dir/vault" || exit 2
    done
  done
  exit "$status"
)
