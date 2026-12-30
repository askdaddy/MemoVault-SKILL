#!/usr/bin/env bash
# Sourced by compare.sh. Each timed call starts with the same empty ledger.
reuse_bench() (
  local size="$1" side dir help mode ledger round order file ok elapsed result bytes extra ordinary
  local TIMEFORMAT='%3R' status=0
  . "$here/../lib/bench.sh" || exit 2
  . "$here/explore-bench.sh" || exit 2
  for side in base candidate; do
    dir="$root/$side"
    mm_bench_ring "$dir/vault/brain/bench" "$size" &&
      mkdir -p "$dir/vault/.memovault" || exit 2
    help="$(invoke "$dir" help)" || exit 2
    if [[ "$help" == *--paired* ]]; then
      : > "$dir/supports-pair" || exit 2
    elif [ "$side" = candidate ]; then exit 2; fi
  done
  for ((round=0;round<=20;round++)); do
    order="base candidate"
    if ((round%2)); then order="candidate base"; fi
    for side in $order; do
      dir="$root/$side"
      ledger="$dir/vault/.memovault/ledger.log"
      for mode in ordinary paired; do
        file="$dir/$mode"
        set -- recall BenchmarkSingleSeed --limit 5 --trace b.a
        if [ "$mode" = paired ]; then
          [ -f "$dir/supports-pair" ] || continue
          set -- "$@" --paired
        fi
        : > "$ledger" || exit 2
        ok=0
        if { time invoke "$dir" "$@" > "$dir/output" 2>/dev/null; } 2>"$dir/time" &&
          read -r elapsed < "$dir/time" && [[ "$elapsed" =~ ^[0-9]+[.][0-9][0-9][0-9]$ ]] &&
          explore_bench_check "$dir" ring on "$size" &&
          bytes="$(awk -v mode="$mode" '
            END {
              if (NR!=1 || $2!="event=recall" || $4!="trace=b.a" ||
                  (mode=="paired" ? $9!~/^obs=2:/ : $9!~/^obs=1:/)) exit 1
              print length($0)+1
            }' "$ledger")"; then
          if [ ! -f "$dir/reference" ]; then cp "$dir/output" "$dir/reference" || exit 2; fi
          if [ ! -f "$file.bytes" ]; then echo "$bytes" > "$file.bytes" || exit 2; fi
          cmp -s "$dir/reference" "$dir/output" && [ "$(cat "$file.bytes")" = "$bytes" ] && ok=1
        fi
        if [ "$round" = 0 ]; then echo "$ok" > "$file.warmup"
        elif [ "$ok" = 1 ]; then printf '%d\n' "$((10#${elapsed/./}))" >> "$file"
        else echo failed >> "$file"; fi || exit 2
      done
    done
  done
  for side in base candidate; do
    dir="$root/$side"
    for mode in ordinary paired; do
      printf 'bench=%s platform=%s backend=%s size=%s mode=%s ' "$side" "$platform" "$backend" "$size" "$mode"
      if [ "$mode" = paired ] && [ ! -f "$dir/supports-pair" ]; then
        printf 'status=unavailable reason=unsupported\n'
        continue
      fi
      file="$dir/$mode"
      read -r ok < "$file.warmup" || exit 2
      bytes=unavailable extra=unavailable
      if result="$(mm_bench_summary "$file" "$ok")"; then
        read -r bytes < "$file.bytes" || exit 2
        if [ -f "$dir/ordinary.bytes" ]; then
          read -r ordinary < "$dir/ordinary.bytes" || exit 2
          extra=$((bytes-ordinary))
        fi
      else status=1; fi
      printf 'warmup_failures=%d %s ledger_bytes=%s extra_ledger_bytes=%s\n' "$((1-ok))" "$result" "$bytes" "$extra"
    done
  done
  exit "$status"
)

# Replay trusted checkouts on a private copy. A fresh observation verifies
# the current policy. Historical records never enter either helper's ledger.
reuse_report() {
  local side dir corpus inputs hidden id query k expected
  failure=fixture
  safe_tree "$fixture" && [ -d "$fixture/brain" ] && [ ! -e "$fixture/.memovault" ] &&
    [ -f "$fixture/reuse.tsv" ] && [ -f "$fixture/history.tsv" ] || return 1
  hidden="$(find "$fixture/brain" \( -name '.*' -o -type f ! -name '*.md' -o -name '*,*' -o -name '* title=*' \) -print)" &&
    [ -z "$hidden" ] || return 1
  inputs="$(fingerprint "$fixture")" && corpus="$(fingerprint "$fixture/brain")" &&
    [ "${#corpus}" = 64 ] || return 1
  awk -F '\t' '
    NF!=4 || $1!~/^[A-Za-z0-9_-]+$/ || seen[$1]++ || $2~/^--|^[ ]|[ ]$|  / ||
      $2=="" || $3!~/^[1-9][0-9]*$/ || $3>999999 || $4=="" || /[\r]/ {exit 1}
    END {if (!NR) exit 1}
  ' "$fixture/reuse.tsv" || return 1
  for side in base candidate; do
    dir="$root/$side"
    failure="${side}_control"
    controls "$dir" && cp -R "$fixture/brain" "$dir/vault/" &&
      [ "$(fingerprint "$dir/vault/brain")" = "$corpus" ] || return 1
  done
  printf 'corpus=%s comparison=isolated-reuse\n' "$corpus"
  while IFS=$'\t' read -r id query k expected || [ -n "$id" ]; do
    set -- recall "$query" --limit "$k"
    for side in base candidate; do
      dir="$root/$side"
      failure="${side}_replay"
      invoke "$dir" "$@" > "$dir/on" && invoke "$dir" "$@" --no-graph > "$dir/off" || return 1
    done
    failure=calibration
    cmp -s "$root/base/on" "$dir/on" && cmp -s "$root/base/off" "$dir/off" &&
      invoke "$dir" "$@" --paired --trace "r.$id" > "$dir/pair" &&
      cmp -s "$dir/on" "$dir/pair" || return 1
    MV_QUERY="$query" MV_OFF="$expected" awk -v id="$id" -v k="$k" \
      -v version="$(cat "$dir/VERSION")" -f "$here/reuse.awk" "$dir/off" "$dir/on" \
      "$dir/vault/.memovault/ledger.log" >> "$root/calibrated" || return 1
  done < "$fixture/reuse.tsv"
  failure=identity
  [ "$(fingerprint "$fixture")" = "$inputs" ] &&
    [ "$(fingerprint "$root/base/vault/brain")" = "$corpus" ] &&
    [ "$(fingerprint "$root/candidate/vault/brain")" = "$corpus" ] || return 1
  failure=history
  awk -F '\t' -v corpus="$corpus" '
    FILENAME==ARGV[1] {
      q[$1]=$2; limit[$1]=$3; policy[$1]=$4; paths[$1]=$5
      print "calibration=" ++n " on=" $6 " off=" $7 " shared=" $8 " displaced=" $7-$8 " added=" $6-$8
      next
    }
    {
      if (NF!=6 || !($1 in q) ||
          $3!~/^[1-9][0-9]*$/ || $2=="" || $4=="" || $4=="-" || $5=="" || $6=="") missing++
      else if ("q:" $2!="q:" q[$1] || "k:" $3!="k:" limit[$1] || $4!=policy[$1]) keys++
      else if ($6!=paths[$1]) drift++
      else if ($5=="-") diagnostic++
      else if ($5!=corpus) mismatch++
      else verified++
    }
    END {
      if (!n || NR==n) exit 1
      printf "history=%d verified=%d diagnostic=%d missing=%d key_drift=%d order_drift=%d snapshot_drift=%d\n",
        NR-n,verified,diagnostic,missing,keys,drift,mismatch
    }
  ' "$root/calibrated" "$fixture/history.tsv" || return 1
  # The scripted actions apply only to the bundled synthetic notes.
  if [ "$corpus" = 00b98866bb3647d61c714bbba366915ba88925900158fda85c8d948c4fc1caaa ]; then
    failure=attribution
    reuse_drill base && reuse_drill candidate || return 1
  else
    printf 'attribution=unavailable reason=custom_snapshot\n'
  fi
  printf 'complete=1 failures=0\n'
}

reuse_drill() {
  local side="$1" dir="$root/$1" group mode="" pair=""
  if [ "$side" = candidate ]; then mode=--reuse; pair=--paired; fi
  for group in linked edgeless; do
    mv "$dir/vault/.memovault" "$dir/before-$group" || return 1
    if [ "$group" = linked ]; then
      invoke "$dir" recall ProbeU46X --limit 5 --trace t.a ${pair:+"$pair"} &&
        invoke "$dir" read brain/lab/D.md --trace t.a &&
        invoke "$dir" cite brain/lab/B.md --trace t.a &&
        invoke "$dir" cite brain/lab/B.md --trace t.a &&
        invoke "$dir" recall ProbeU46X --limit 5 --trace t.b ${pair:+"$pair"} &&
        invoke "$dir" cite brain/lab/A.md --trace t.b &&
        invoke "$dir" recall ProbeU46X --limit 5 --trace t.c ${pair:+"$pair"} || return 1
    else
      invoke "$dir" recall Signal46 --limit 5 --trace t.d ${pair:+"$pair"} &&
        invoke "$dir" cite brain/lab/Signal46.md --trace t.d || return 1
    fi > /dev/null
    invoke "$dir" observe ${mode:+"$mode"} | awk -F= -v side="$side" -v group="$group" '
      /^current\.[a-z0-9_]+_7d=/ {v[substr($1,9,length($1)-11)]=$2}
      END {
        linked=(group=="linked")
        if (v["cite"]!=(linked?3:1) || v["tracked_exposures"]!=(linked?9:5) ||
            v["cite_exposures"]!=(linked?2:1) || v["read_exposures"]!=linked) exit 1
        printf "attribution=%s group=%s events=%d cited_positions=%d",side,group,v["cite"],v["cite_exposures"]
        if (side=="base") {print " added=unavailable"; exit}
        if (v["comparable_cites"]!=v["cite_exposures"] || v["added_cites"]!=1 ||
            v["graph_added_cites"]!=linked || v["fulltext_added_cites"]!=(1-linked) ||
            v["displaced"]!=(1-linked)) exit 1
        printf " added=1/%d graph=%d fulltext=%d displaced=%d\n",v["comparable_cites"],
          v["graph_added_cites"],v["fulltext_added_cites"],v["displaced"]
      }' || return 1
  done
}
