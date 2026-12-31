#!/usr/bin/env bash
# Sourced by compare.sh after staging both trusted runtimes.
related_supported() {
  local help
  help="$(invoke "$1" help)" || return 2
  [[ "$help" == *"  related --json "* ]]
}

related_report() {
  local side dir corpus mode trials arm="" model=all
  failure=fixture
  safe_tree "$fixture" && [ -d "$fixture/brain" ] && [ -f "$fixture/queries.tsv" ] &&
    [ -f "$fixture/expect.tsv" ] && [ ! -e "$fixture/.memovault" ] || return 1
  corpus="$(fingerprint "$fixture")" || return 1
  printf 'corpus=%s comparison=same-input historical_snapshot=unavailable\n' "$corpus"
  for side in base candidate; do
    dir="$root/$side"
    failure="${side}_view"
    cp -R "$fixture/brain" "$dir/vault/" || return 1
    if [ -d "$fixture/daily" ]; then cp -R "$fixture/daily" "$dir/vault/" || return 1; fi
    scan "$dir" related > "$dir/graph" || return 1
  done
  failure=identity
  cmp -s "$root/base/graph" "$root/candidate/graph" || return 1
  awk -F '\t' '$1=="node"{print $2}' "$dir/graph" > "$root/files" || return 1
  failure=controls
  for mode in 1 0; do
    awk -v structural=1 -v historical="$mode" -f "$here/compare.awk" \
      "$dir/graph" "$fixture/queries.tsv" "$fixture/expect.tsv" > "$root/report-$mode" || return 1
    if [ "$mode" = 1 ]; then
      sed -n '/^discovery=/s/^/historical_/p; /^unlinked_signal=/s/^/historical_/p' "$root/report-1"
    else
      sed '/^control[[:space:]]/d' "$root/report-0"
      grep '^control[[:space:]]' "$root/report-0" > "$root/controls" || [ "$?" = 1 ] || return 1
    fi
  done
  trials=/dev/null
  if [ -f "$fixture/trials.tsv" ]; then trials="$fixture/trials.tsv"; fi
  for side in base candidate; do
    dir="$root/$side"
    failure="${side}_related"
    related_supported "$dir" || {
      [ "$?" = 1 ] || return 2
      printf 'capability=related arm=%s status=unavailable reason=not_implemented\n' "$side"
      continue
    }
    printf 'capability=related arm=%s status=measured\n' "$side"
    if [ -n "${1:-}" ]; then
      arm=B; model=all
      if [ "$side" = base ]; then
        arm=A
        if [ "$1" = --value-tags ]; then model=tag; fi
      fi
    fi
    for mode in hidden labeled; do
      MV_ROOT="$dir/vault" awk -F '\t' -v related=1 -v batch=1 -v limit=5 -v mode="$mode" -v exportArm="$arm" -v exportModel="$model" \
        -f "$dir/scripts/lib/output.awk" -f "$dir/scripts/lib/related.awk" -f "$here/association.awk" \
        "$root/files" "$dir/rows" "$root/controls" "$trials" "$fixture/expect.tsv" || return 1
    done
  done
  failure=identity
  [ "$(fingerprint "$fixture")" = "$corpus" ] || return 1
  printf 'complete=1 failures=0\n'
}

related_bench() (
  local size="$1" side dir mode file round elapsed ok result TIMEFORMAT='%3R' status=0 warmup
  . "$here/../lib/bench.sh" || exit 2
  for side in base candidate; do
    dir="$root/$side"
    related_supported "$dir" || {
      [ "$?" = 1 ] || return 2
      printf 'bench=%s related=unavailable\n' "$side"
      continue
    }
    mm_bench_ring "$dir/vault/brain/bench" "$size" || exit 2
    for file in Node0 Node2; do
      printf 'Probe_443\n' >> "$dir/vault/brain/bench/$file.md" || exit 2
    done
    for mode in note draft; do
      file="$dir/times-$mode"
      set -- related --json Node0
      [ "$mode" = note ] || set -- related --json --draft
      for ((round=0;round<=20;round++)); do
        ok=0
        if { time printf '%s\n' --- 'title: Timing' 'domain: lab' 'tags: []' --- Probe_443 |
          invoke "$dir" "$@" > "$dir/output" 2>/dev/null; } 2>"$dir/time" &&
          read -r elapsed < "$dir/time" && [[ "$elapsed" =~ ^[0-9]+[.][0-9][0-9][0-9]$ ]] &&
          grep -q '"path":"brain/bench/Node2.md"' "$dir/output"; then ok=1; fi
        if [ "$round" = 0 ]; then warmup=$ok
        elif [ "$ok" = 1 ]; then printf '%d\n' "$((10#${elapsed/./}))" >> "$file"
        else printf 'failed\n' >> "$file"; fi
      done
      result="$(mm_bench_summary "$file" "$warmup")" || status=1
      printf 'bench=%s platform=%s backend=%s size=%s mode=%s %s\n' \
        "$side" "$platform" "$backend" "$size" "$mode" "$result"
    done
  done
  exit "$status"
)

# Suppress all labels, model scores and query text. The resulting table is
# private input for value.sh, never a packet for a judge.
value_report() {
  local side dir arm model graph corpus
  related_report "$1" > "$root/association" || return 1
  if grep -q '^capability=related .* status=unavailable' "$root/association"; then
    grep '^capability=related ' "$root/association"
    printf 'comparison=unavailable reason=missing_capability\n'
    return
  fi
  failure=value_manifest
  corpus="$(awk -F '[= ]' '/^corpus=/{print $2}' "$root/association")" || return 1
  graph="$(digest < "$root/base/graph")" || return 1
  for side in base candidate; do
    dir="$root/$side"
    arm=B; model=all
    if [ "$side" = base ]; then
      arm=A
      if [ "$1" = --value-tags ]; then model=tag; fi
    fi
    awk -v arm="$arm" -v side="$side" -v model="$model" -v graph="$graph" -v corpus="$corpus" '
      $1=="side=" side {
        sub(/^head=/,"",$3); sub(/^runtime=/,"",$4)
        print "arm",arm,$3,$4,corpus,graph,"active-v1","masked-v1",3,model
      }' OFS='\t' "$root/header" || return 1
    if [ -s "$fixture/queries.tsv" ]; then
      failure=value_recall
      cp "$fixture/queries.tsv" "$dir/vault/" &&
        relevance "$dir" > /dev/null || return 1
      awk -F '\t' -v OFS='\t' -v arm="$arm" '
        FILENAME==ARGV[1] {id[$1]="n" NR; next}
        FILENAME==ARGV[2] {
          if (!("q:" $1 in first)) first["q:" $1]="r" FNR
          origin["q" FNR]=first["q:" $1]
          next
        }
        $3=="on" && $1=="rank" {
          if (!($4 in id)) exit 1
          if (++n<=3) items=items (n==1?"":",") id[$4]
        }
        $3=="on" && $1=="end" {
          print "show",arm,$2,"recall",origin[$2],(items?items:"-")
          n=0; items=""
        }' "$root/files" "$dir/vault/queries.tsv" "$dir/data" || return 1
    fi
  done
  failure=identity
  [ "$(fingerprint "$fixture")" = "$corpus" ] || return 1
  awk -F '\t' '$1=="show"' "$root/association"
}
