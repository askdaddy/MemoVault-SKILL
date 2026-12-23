#!/usr/bin/env bash
# scripts/lib/eval.sh - recall eval harness. Sourced by memovault.sh. Bash 3.2.

# cases.tsv: id<TAB>query<TAB>expected title, path:<relative path>, or -.
mm_eval_run() {
  local arg paired=0 report
  for arg in "$@"; do
    [ "$arg" != --compare-graph ] || paired=1
  done
  if [ "$paired" = 0 ]; then
    mm_eval_main "$@"
    return $?
  fi
  # Include the fixture and path guards in the execution failure boundary.
  # No partial report is published if either side failed.
  report="$(mm_eval_main "$@")" || return 2
  printf '%s\n' "$report"
  case "$report" in *" on_pass=0") return 1 ;; esac
}

mm_eval_main() {
  local fixture="" limit=5 compare=0
  local graph_flag="" have_fixture=0 have_limit=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --fixture|--limit)
        [ $# -ge 2 ] || mm_die "eval: $1 requires a value"
        if [ "$1" = --fixture ]; then
          [ "$paired" = 0 ] || { [ "$have_fixture" = 0 ] && [ -n "$2" ]; } || mm_die "eval: invalid fixture option"
          fixture="$2"; have_fixture=1
        else
          [ "$paired" = 0 ] || [ "$have_limit" = 0 ] || mm_die "eval: duplicate limit"
          limit="$2"; have_limit=1
        fi
        shift 2
        ;;
      --no-graph) graph_flag=--no-graph; shift ;;
      --compare-graph)
        [ "$compare" = 0 ] || mm_die "eval: duplicate --compare-graph"
        compare=1; shift ;;
      *) [ "$paired" = 0 ] || mm_die "eval: unexpected argument"; shift ;;
    esac
  done
  case "$limit" in
    ''|*[!0-9]*) mm_die "eval: limit must be a nonnegative integer" ;;
  esac
  if [ "$paired" = 1 ]; then
    [ "$compare" = 1 ] && [ -z "$graph_flag" ] && [ "$limit" -ge 0 ] 2>/dev/null ||
      mm_die "eval: comparison requires both graph modes and a valid limit"
  fi
  if [ -z "$fixture" ]; then
    fixture="$MM_SOURCE/scripts/e2e/fixtures/eval-memory"
  fi
  local MM_VAULT="$fixture" MM_PHYSICAL="" ranked_limit="$limit"
  [ -d "$fixture" ] || mm_die "missing fixture"
  mm_path_start eval
  [ -n "$graph_flag" ] || mm_rel_prepare
  local cases="$MM_VAULT/cases.tsv"
  [ -f "$cases" ] || mm_die "eval: cases.tsv not found in $fixture"
  [ -d "$fixture/brain" ] || mm_die "eval: brain/ missing in $fixture"

  [ "$ranked_limit" -ge 5 ] || ranked_limit=5
  if [ "$paired" = 1 ]; then
    mm_eval_pair
  else
    mm_eval_cases "$graph_flag"
  fi
}

mm_eval_cases() {
  local graph_flag="$1" id q expect out path title rank position hit matched
  local total=0 positives=0 hits=0 top1=0 top5=0 negatives=0 false_returns=0
  while IFS=$'\t' read -r id q expect || [ -n "$id" ]; do
    case "$id" in ''|'#'*) continue ;; esac
    [ -n "$q" ] && [ -n "$expect" ] || continue
    total=$((total + 1))
    out="$(mmfs_recall_ranked 1 "$q" --limit "$ranked_limit" ${graph_flag:+"$graph_flag"})" || return 1
    rank=0
    matched=0
    position=0
    hit=0
    if [ "$expect" = - ]; then
      negatives=$((negatives + 1))
      hit=1
      if [ -n "$out" ] && [ "$limit" -gt 0 ]; then
        false_returns=$((false_returns + 1))
        hit=0
      fi
    else
      positives=$((positives + 1))
      while IFS=$'\t' read -r path title; do
        [ -n "$path" ] || continue
        position=$((position + 1))
        case "$expect" in
          path:*) [ "$path" = "${expect#path:}" ] || continue ;;
          *) [ "$title" = "$expect" ] || continue ;;
        esac
        matched="$position"
        if [ "$position" -le "$limit" ]; then
          hit=1
          rank="$position"
          hits=$((hits + 1))
        fi
        [ "$position" -ne 1 ] || top1=$((top1 + 1))
        [ "$position" -gt 5 ] || top5=$((top5 + 1))
        break
      done <<< "$out"
    fi
    if [ "$paired" = 1 ]; then
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$q" "$expect" "$hit" "$rank" "$matched"
    else
      printf 'case=%s hit=%s rank=%s expect=%s\n' "$id" "$hit" "$rank" "$expect"
    fi
  done < "$cases"
  [ "$paired" = 0 ] || return 0

  local pct=0 pct1=0 pct5=0
  if [ "$positives" -gt 0 ]; then
    pct=$((hits * 100 / positives))
    pct1=$((top1 * 100 / positives))
    pct5=$((top5 * 100 / positives))
  fi
  printf 'hit_at_k=%s cases=%s hits=%s\n' "$pct" "$total" "$hits"
  printf 'top1=%s top5=%s positives=%s no_answer=%s false_returns=%s\n' \
    "$pct1" "$pct5" "$positives" "$negatives" "$false_returns"
  if [ "$positives" -gt 0 ] && [ "$pct" -lt 80 ]; then
    return 1
  fi
  return 0
}

# Run the original scorer twice, including its fixed Top 1/5 depth.
mm_eval_pair() {
  local off on
  LC_ALL=C awk -F '\t' '
    /^#/ || !length { next }
    NF != 3 || $1 !~ /^[a-zA-Z0-9_.-]+$/ || seen[$1]++ ||
      $2 !~ /[^[:space:]]/ || $2 ~ /^--/ || $3 !~ /[^[:space:]]/ ||
      $2 ~ /[[:cntrl:]]/ || $3 ~ /[[:cntrl:]]/ ||
      ($3 ~ /^path:/ && ($3 !~ /^path:brain\/.+\.md$/ || $3 ~ /\/\.\.\//)) { exit 1 }
    { n++ }
    END { if (!n) exit 1 }
  ' "$cases" || mm_die "eval: invalid comparison fixture"
  off="$(mm_eval_cases --no-graph)" && on="$(mm_eval_cases "")" ||
    mm_die "eval: comparison execution failed"
  # A relation alias can resolve a link without matching a displayed title.
  local path link title
  while IFS=$'\t' read -r path link; do
    [[ "$path" == brain/* && -z "$link" ]] || continue
    title="$(mmfs_get_prop "$MM_VAULT/$path" title)" || return 1
    if [ -z "$title" ]; then title="${path##*/}"; title="${title%.md}"; fi
    printf '%s\t%s\n' "$path" "$title" || return 1
  done < "$MM_REL_DIR/files" > "$MM_REL_DIR/display" || return 1
  printf '%s\n%s\n' "$off" "$on" | mm_eval_summary "$MM_REL_DIR/display"
}

mm_eval_summary() {
  LC_ALL=C awk -F '\t' '
    FILENAME == ARGV[1] {
      files[$1]=1
      key="title:" $2
      # Some awks insert the left-hand entry before testing membership.
      if (NF==2) {
        if (key in names && names[key]!=$1) names[key]="?"
        else names[key]=$1
      }
      next
    }
    NF != 6 { bad=1; exit 1 }
    {
      side=seen[$1]++
      if (side > 1) { bad=1; exit 1 }
      if ($3=="-") errors[side] += !$4
      else {
        hits[side]+=$4
        top1[side]+=($6==1)
        top5[side]+=($6>0 && $6<=5)
      }
      if (!side) { n++; hit[$1]=$4; rank[$1]=$5; ref[$1]=$2 FS $3; next }
      if (ref[$1] != $2 FS $3) { bad=1; exit 1 }
      printf "case=%s off_hit=%d off_rank=%d on_hit=%d on_rank=%d\n",$1,hit[$1],rank[$1],$4,$5
      if ($3=="-") { neg++; next }
      pos++
      if (!hit[$1]) outcome=($4 ? "gained" : "neither")
      else if (!$4) outcome="lost"
      else if ($5<rank[$1]) outcome="improved"
      else outcome=($5>rank[$1] ? "declined" : "unchanged")
      counts[outcome]++
      path=($3 ~ /^path:/ ? substr($3,6) : names["title:" $3])
      if (!(path in files) || path !~ /^brain\//) { unresolved++; next }
      # A length prefix keeps the original query bytes and the path distinct.
      key=length($2) ":" $2 path
      pair=hit[$1] FS rank[$1] FS $4 FS $5
      if (key in scenario && scenario[key]!=pair) conflict[key]=1
      scenario[key]=pair
      result[key]=outcome
    }
    END {
      if (bad || !n || n != pos+neg) exit 1
      for (key in scenario) {
        if (key in conflict) { conflicts++; continue }
        distinct++; unique[result[key]]++
      }
      printf "cases=%d positives=%d no_answer=%d\n",n,pos,neg
      printf "gained=%d lost=%d improved=%d declined=%d unchanged=%d neither=%d\n",
        counts["gained"],counts["lost"],counts["improved"],counts["declined"],counts["unchanged"],counts["neither"]
      printf "distinct=%d unresolved=%d distinct_gained=%d distinct_lost=%d distinct_improved=%d distinct_declined=%d distinct_unchanged=%d distinct_neither=%d\n",
        distinct,unresolved,unique["gained"],unique["lost"],unique["improved"],unique["declined"],unique["unchanged"],unique["neither"]
      printf "distinct_conflicts=%d\n",conflicts
      for (i=0;i<2;i++) {
        pct=(pos ? int(hits[i]*100/pos) : -1)
        pass[i]=(pos ? (pct>=80) : -1)
        printf "mode=%s hits=%d hit_at_k=%d top1_hits=%d top5_hits=%d false_returns=%d\n",
          (i ? "on" : "off"),hits[i],pct,top1[i],top5[i],errors[i]
      }
      printf "false_returns_delta=%d\n",errors[1]-errors[0]
      printf "complete=1 off_pass=%d on_pass=%d\n",pass[0],pass[1]
    }
  ' "$1" -
}
