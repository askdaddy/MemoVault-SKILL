#!/usr/bin/env bash
# Development only. Use trusted checkouts and a disposable Markdown snapshot.
set -uo pipefail
export LC_ALL=C
unset CDPATH
umask 077

fail() {
  printf 'comparison=unavailable reason=%s failures=1\n' "$1" >&2
  exit 2
}

physical() { (cd -P -- "$1" && pwd -P) 2>/dev/null; }
separate() { [[ "$1" != / && "$2" != / && "$1/" != "$2/"* && "$2/" != "$1/"* ]]; }

# Include relative paths and contents in a reproducible digest.
digest() {
  if command -v sha256sum >/dev/null; then sha256sum
  else shasum -a 256
  fi | awk 'NR==1 {print $1}'
}

fingerprint() (
  cd "$1" || exit 1
  find . -type f -print | sort | while IFS= read -r name; do
    printf '%s\t' "$name"
    digest < "$name" || exit 1
  done | digest
)

# Refuse links, devices, non-portable record separators and unreadable files
# before copying. No files from the corpus are executed.
safe_tree() {
  local bad
  [ -d "$1" ] && [ ! -L "$1" ] && [ -r "$1" ] && [ -x "$1" ] || return 1
  bad="$(find "$1" \( ! -type d ! -type f -o -type f -links +1 -o -name '*[[:cntrl:]]*' \) -print)" &&
    [ -z "$bad" ]
}

stage() {
  local src="$1" dst="$2" file version actual revision=unknown pre hash
  [ ! -e "$src/env.sh" ] && [ ! -L "$src/env.sh" ] &&
    [ ! -L "$src/scripts" ] && safe_tree "$src/scripts/lib" || return 1
  mkdir -p "$dst"/{scripts/lib,home,tmp,vault} || return 1
  for file in VERSION scripts/memovault.sh; do
    [ -f "$src/$file" ] && [ ! -L "$src/$file" ] && cp "$src/$file" "$dst/$file" || return 1
  done
  cp "$src"/scripts/lib/*.{sh,awk} "$dst/scripts/lib/" || return 1
  [ ! -L "$src/install" ] && safe_tree "$src/install/lib" &&
    mkdir -p "$dst/install/lib" && cp "$src/install/lib/resolve.sh" "$dst/install/lib/" || return 1
  hash="$(fingerprint "$dst")" || return 1
  [ "${#hash}" = 64 ] || return 1
  if [ -e "$src/.git" ]; then
    revision="$(env -i PATH="$PATH" HOME="$dst/home" git -C "$src" rev-parse --verify HEAD)" || return 1
    [[ "$revision" =~ ^[a-f0-9]+$ ]] || return 1
  fi
  version="$(cat "$dst/VERSION")" && [[ "$version" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]] || return 1
  actual="$(invoke "$dst" --version)" && [ "$actual" = "$version" ] || return 1
  pre="$(invoke "$dst" preflight)" &&
    [ "$pre" = "runtime=shell mode=fs vault=$dst/vault search=$backend forced=0"$'\n'"source=$dst" ] || return 1
  printf 'side=%s version=%s head=%s runtime=%s\n' "${dst##*/}" "$version" "$revision" "$hash"
}

invoke() (
  local dir="$1"
  shift
  cd "$dir" && env -i PATH="$PATH" LC_ALL=C TMPDIR="$dir/tmp" HOME="$dir/home" \
    AGENT_MEMO_VAULT="$dir/vault" "$dir/scripts/memovault.sh" "$@"
)

# Keep the ring and percentile definition shared with the installed bench.
# Dense nodes have eight distinct outgoing edges instead of one.
measure() (
  local size="$1" shape side round flag order dir file ok result expected query i j
  local status=0 TIMEFORMAT='%3R' elapsed
  . "$here/../lib/bench.sh" || exit 2
  for shape in ring dense; do
    dir="$root/$shape"
    mm_bench_ring "$dir/brain/bench" "$size" || exit 2
    if [ "$shape" = dense ]; then
      for ((i=0;i<size;i++)); do
        for ((j=2;j<=8;j++)); do
          printf '[[Node%d]]\n' "$(((i+j)%size))"
        done >> "$dir/brain/bench/Node$i.md" || exit 2
      done
    fi
    for side in base candidate; do
      rm -rf "$root/$side/vault/brain" &&
        cp -R "$dir/brain" "$root/$side/vault/" || exit 2
    done
    for query in BenchmarkZeroSeed BenchmarkSingleSeed; do
      for ((round=0;round<=20;round++)); do
        order="base candidate"
        if ((round%2)); then order="candidate base"; fi
        for side in $order; do
          for flag in off on; do
            file="$root/$shape-$query-$side-$flag"
            set -- recall "$query" --limit 5
            expected=0
            if [ "$query" = BenchmarkSingleSeed ]; then
              expected=1
              if [ "$flag" = on ]; then
                expected=3
                [ "$shape" != dense ] || expected=5
              fi
            fi
            [ "$flag" = on ] || set -- "$@" --no-graph
            ok=0
            if { time invoke "$root/$side" "$@" > "$root/output" 2>/dev/null; } 2> "$root/time" &&
              read -r elapsed < "$root/time" && [[ "$elapsed" =~ ^[0-9]+[.][0-9][0-9][0-9]$ ]] &&
              [ "$(grep -c '^path=' "$root/output")" = "$expected" ]; then ok=1; fi
            if [ "$round" = 0 ]; then
              printf '%s\n' "$ok" > "$file.warmup"
            elif [ "$ok" = 1 ]; then
              printf '%s\n' "$((10#${elapsed%.*}*1000+10#${elapsed#*.}))" >> "$file"
            else
              printf 'failed\n' >> "$file"
            fi || exit 2
          done
        done
      done
      for side in base candidate; do
        for flag in off on; do
          file="$root/$shape-$query-$side-$flag"
          read -r ok < "$file.warmup" || exit 2
          result="$(mm_bench_summary "$file" "$ok")" || status=1
          printf 'bench=%s platform=%s backend=%s size=%d shape=%s query=%s graph=%s warmup_failures=%d %s\n' \
            "$side" "$platform" "$backend" "$size" "$shape" "$query" "$flag" "$((1-ok))" "$result"
        done
      done
    done
  done
  exit "$status"
)

main() {
  [ "$#" = 2 ] || [ "$#" = 4 ] || fail usage
  here="$(physical "$(dirname "$0")")" || fail driver
  [ -n "$1" ] && [ -n "$2" ] && base="$(physical "$1")" && candidate="$(physical "$2")" || fail runtime
  separate "$base" "$candidate" || fail overlap
  fixture="$here/fixtures/connection"
  case "${3:-}" in
    --fixture|--related|--explore|--reuse|--value|--value-tags) [ -n "$4" ] && fixture="$(physical "$4")" || fail fixture
      separate "$fixture" "$base" && separate "$fixture" "$candidate" || fail overlap ;;
    --bench|--bench-related|--bench-explore|--bench-reuse) case "$4" in 100|500|1000) ;; *) fail size ;; esac ;;
    '') [ "$#" = 2 ] || fail usage ;;
    *) fail usage ;;
  esac
  caller="${AGENT_MEMO_VAULT:-$HOME/.agent-memo-vault}"
  if [ -e "$caller" ] || [ -L "$caller" ]; then
    caller="$(physical "$caller")" && separate "$fixture" "$caller" &&
      separate "$base" "$caller" && separate "$candidate" "$caller" || fail caller
  fi
  backend=grep
  if command -v rg >/dev/null; then backend=rg; fi
  platform="$(uname -s)" || fail platform
  root="$(mktemp -d /tmp/mv-compare.XXXXXXXX)" || fail temporary
  trap 'rm -rf "$root"' EXIT
  trap 'exit 130' INT TERM HUP
  root="$(physical "$root")" || fail temporary
  separate "$fixture" "$root" && separate "$base" "$root" && separate "$candidate" "$root" || fail overlap
  printf 'format=mv-comparison-v1 platform=%s backend=%s\n' "$platform" "$backend" > "$root/header"
  stage "$base" "$root/base" >> "$root/header" 2>/dev/null || fail base
  stage "$candidate" "$root/candidate" >> "$root/header" 2>/dev/null || fail candidate
  exploring=0
  case "${3:-}" in
    --value|--value-tags)
      . "$here/association.sh" || fail driver
      value_report "$3" > "$root/report" 2>/dev/null || fail "$failure"
      cat "$root/report"
      return ;;
    --reuse|--bench-reuse)
      . "$here/reuse.sh" || fail driver
      if [ "$3" = --bench-reuse ]; then
        cat "$root/header"
        reuse_bench "$4" 2>/dev/null
        return $?
      fi
      reuse_report > "$root/report" 2>/dev/null || fail "$failure"
      cat "$root/header" "$root/report"
      return ;;
    --bench-explore)
      . "$here/explore-bench.sh" || fail driver
      cat "$root/header"
      explore_bench "$4" 2>/dev/null
      return $? ;;
    --explore)
      . "$here/verify-explore.sh" || fail driver
      exploring=1 ;;
  esac
  if [ "${3:-}" = --related ] || [ "${3:-}" = --bench-related ]; then
    . "$here/association.sh" || fail driver
    if [ "$3" = --bench-related ]; then
      cat "$root/header"
      related_bench "$4"
      return $?
    fi
    related_report > "$root/report" 2>/dev/null || fail "$failure"
    cat "$root/header" "$root/report"
    return
  fi
  if [ "${3:-}" = --bench ]; then
    cat "$root/header"
    measure "$4" 2>/dev/null
    return $?
  fi
  compare > "$root/report" 2>/dev/null || fail "$failure"
  cat "$root/header" "$root/report"
}

# Project identities with the selected implementation. Keep raw paths inside
# the private staging area. Display names are deliberately not identities.
scan() (
  cd "$1" || exit 1
  export HOME="$PWD/home" TMPDIR="$PWD/tmp"
  MM_ROOT="$PWD/scripts" MM_VAULT="$PWD/vault"
  mm_die() { exit 1; }
  . scripts/lib/path.sh && . scripts/lib/relations.sh && . scripts/lib/fs.sh || exit 1
  mm_path_start eval
  MM_EXPLAIN=0
  if [ "${2:-}" = evidence ]; then MM_EXPLAIN=1; fi
  mm_rel_prepare
  if [ "${2:-}" = related ]; then
    cp "$MM_REL_DIR/rows" "$PWD/rows" || exit 1
  fi
  if [ "$MM_EXPLAIN" = 1 ]; then
    if [ -f "$MM_REL_DIR/proof" ]; then
      cp "$MM_REL_DIR/proof" "$PWD/proof" || exit 1
    else
      printf 'unavailable\n' > "$PWD/proof" || exit 1
    fi
  fi
  sort "$MM_REL_DIR/files" | while IFS= read -r path; do
    [[ "$path" = brain/* ]] || continue
    file="$MM_VAULT/$path"
    mmfs_search_file_ok "$file" "" "" "" 0 0 || continue
    mmfs_is_moc "$file" && continue
    case "$path" in *' title='*|*,*) exit 1 ;; esac
    title="$(mmfs_get_prop "$file" title)" && tags="$(mmfs_get_prop "$file" tags)" || exit 1
    if [ -z "$title" ]; then title="${path##*/}"; title="${title%.md}"; fi
    aliases="$(mmfs_get_prop "$file" aliases)" || exit 1
    printf 'node\t%s\t%s\t%s\t%s\n' "$path" "$title" "$tags" "$aliases"
  done || exit 1
  awk -F '\t' '$9=="resolved" && $2!=$10 {print "edge\t" $2 "\t" $10}' "$MM_REL_DIR/rows" | sort -u
)

# Validate completeness and the independent CLI prefixes against eval's
# strict search path. A low score is valid only with a complete paired run.
replay() {
  local dir="$1" group="$2" id query target flag k rc=0 ceiling=100 nodes
  local cases="$dir/vault/cases.tsv" rows="$dir/results" max="$dir/max"
  # Include every direct match when identifying the protected query seeds.
  if [ "$exploring" = 1 ] && [ "$group" = relevance ]; then
    nodes="$(awk 'END{print NR}' "$dir/paths")" || return 1
    if [ "$nodes" -gt 100 ]; then ceiling="$nodes"; fi
  fi
  : > "$rows" || return 1
  while IFS=$'\t' read -r id query target; do
    for flag in off on; do
      set -- recall "$query"
      [ "$flag" = on ] || set -- "$@" --no-graph
      for k in "$ceiling" 1 3 5 10; do
        invoke "$dir" "$@" --limit "$k" | awk '
          !/^path=.* title=.* kind=.* heat=.* snippet=/ {exit 1}
          {sub(/^path=/,""); sub(/ title=.*/,""); print}
        ' > "$dir/list" || return 1
        if [ "$k" = "$ceiling" ]; then
          cp "$dir/list" "$max" || return 1
          awk -v id="$id" -v mode="$flag" -v ceiling="$ceiling" '
            NR>ceiling || seen[$0]++ {exit 1}
            {print "rank\t" id "\t" mode "\t" $0}
            END {print "end\t" id "\t" mode "\t" NR+0}
          ' "$max" >> "$rows" || return 1
        else
          head -n "$k" "$max" | cmp -s - "$dir/list" || return 1
        fi
      done
    done
  done < "$cases"
  invoke "$dir" eval --fixture "$dir/vault" --compare-graph --limit "$ceiling" > "$dir/pair" || rc=$?
  [ "$rc" -le 1 ] || return 1
  awk -F '\t' -v rc="$rc" '
    FILENAME==ARGV[1] {want[$1]=$3; n++; next}
    FILENAME==ARGV[2] {
      key=$2 SUBSEP $3
      if ($1=="rank") {
        pos[key]++
        if ("path:" $4==want[$2]) rank[key]=pos[key]
      } else if ($1=="end" && $4==pos[key]+0) done[key]++
      next
    }
    /^case=/ {
      split($0,a," "); id=substr(a[1],6)
      if (!(id in want) || seen[id]++) exit 1
      line=a[1]
      for(i=1;i<=2;i++) {
        flag=(i==1?"off":"on"); key=id SUBSEP flag
        if (done[key]!=1) exit 1
        r=rank[key]+0; h=(want[id]=="-" ? !pos[key] : r>0)
        line=line " " flag "_hit=" h " " flag "_rank=" r
      }
      if (line!=$0) exit 1
      count++
    }
    /^complete=1 off_pass=(-1|0|1) on_pass=(-1|0|1)$/ {last=FNR; gate=($0~/on_pass=0$/)}
    END {if (!n || n!=count || last!=FNR || gate!=rc) exit 1}
  ' "$cases" "$rows" "$dir/pair" || return 1
  printf 'replay=%s group=%s complete=1 exit=%s\n' "${dir##*/}" "$group" "$rc"
  cat "$rows" >> "$dir/data"
}

# An edgeless input cannot reveal an ignored graph flag. Exercise a known
# edge independently, then put all its notes and ledger outside the run.
controls() {
  local dir="$1" mode want actual
  mkdir -p "$dir/vault/brain/check" || return 1
  printf 'CanarySeed [[Other]]\n' > "$dir/vault/brain/check/Entry.md" &&
    printf 'ordinary\n' > "$dir/vault/brain/check/Other.md" || return 1
  for mode in off on; do
    set -- recall CanarySeed --limit 5
    want=1
    if [ "$mode" = off ]; then set -- "$@" --no-graph; else want=2; fi
    actual="$(invoke "$dir" "$@" | grep -c '^path=brain/check/')" &&
      [ "$actual" = "$want" ] || return 1
  done
  actual="$(invoke "$dir" recall CanarySeed --limit 1 | grep -c '^path=brain/check/')" &&
    [ "$actual" = 1 ] || return 1
  mv "$dir/vault" "$dir/control" && mkdir "$dir/vault"
}

# Verify the public command against the untouched snapshot, before any probes.
# Only an absent capability is optional. A failed call must stop the report.
explore_collect() {
  local dir="$1" entry help
  help="$(invoke "$dir" help)" || return 1
  if [[ "$help" != *"  explore "* ]]; then
    printf 'unsupported\n'
    return
  fi
  while IFS= read -r entry; do
    printf 'entry\t%s\n' "$entry" &&
      invoke "$dir" explore "$entry" --hops 2 --explain > "$dir/explored" &&
      explore_verify "$dir" "$entry" "$dir/explored" || return 1
  done < "$dir/paths"
  [ "$(fingerprint "$dir/vault")" = "$corpus" ]
}

relevance() {
  local dir="$1"
  # Relevance is measured before probes change the input text.
  awk -F '\t' '
    NF!=4 || $1~/^--/ || $1!~/[^[:space:]]/ || $0~/\r/ || $2=="" || $3=="" || $4=="" {exit 1}
    {split($2,t,","); print "q" NR "\t" $1 "\t" (t[1]~/^brain\// ? "path:" t[1] : "-")}
  ' "$dir/vault/queries.tsv" > "$dir/vault/cases.tsv" || return 1
  if [ -s "$dir/vault/cases.tsv" ]; then replay "$dir" relevance || return 1; fi
}

collect() {
  local dir="$1" path token id
  controls "$dir" && cp -R "$fixture/." "$dir/vault/" &&
    chmod -R u+rwX "$dir/vault" &&
    [ "$(fingerprint "$dir/vault")" = "$corpus" ] &&
    scan "$dir" evidence > "$dir/graph" || return 1
  awk -F '\t' '$1=="node"{if(NF!=5) exit 1; print $2} END{if(!NR)exit 1}' "$dir/graph" > "$dir/paths" &&
    [ -s "$dir/paths" ] || return 1
  if [ "$exploring" = 1 ]; then
    failure="${dir##*/}_explore"
    explore_collect "$dir" > "$dir/exploration" || return 1
    failure="${dir##*/}_replay"
  fi
  : > "$dir/data" || return 1
  relevance "$dir" || return 1
  id=0
  while IFS= read -r path; do
    id=$((id+1))
    token="MVProbe${corpus}X${id}Z"
    printf '\n%s\n' "$token" >> "$dir/vault/$path" || return 1
    printf 'n%s\t%s\tpath:%s\n' "$id" "$token" "$path"
  done < "$dir/paths" > "$dir/vault/cases.tsv" || return 1
  scan "$dir" | cmp -s - "$dir/graph" && replay "$dir" entry
}

compare() {
  local corpus hidden
  failure=fixture
  safe_tree "$fixture" && [ -d "$fixture/brain" ] && [ -f "$fixture/queries.tsv" ] &&
    [ -f "$fixture/expect.tsv" ] && [ ! -e "$fixture/.memovault" ] || return 1
  # Dot files (including macOS resource forks) differ between search backends.
  hidden="$(find "$fixture/brain" \( -name '.*' -o -type f ! -name '*.md' \) -print)" &&
    [ -z "$hidden" ] || return 1
  corpus="$(fingerprint "$fixture")" && [ "${#corpus}" = 64 ] || return 1
  printf 'corpus=%s comparison=same-input historical_snapshot=unavailable\n' "$corpus"
  failure=base_replay
  collect "$root/base" || return 1
  failure=candidate_replay
  collect "$root/candidate" || return 1
  failure=identity
  cmp -s "$root/base/graph" "$root/candidate/graph" &&
    [ "$(fingerprint "$fixture")" = "$corpus" ] || return 1
  failure=invalid_records
  set -- "$root/base/graph" "$fixture/queries.tsv" \
    "$fixture/expect.tsv" "$root/base/data" "$root/candidate/data" \
    "$root/base/proof" "$root/candidate/proof"
  if [ "$exploring" = 1 ]; then
    set -- -v exploring=1 -f "$here/exploration.awk" "$@" "$root/base/exploration" "$root/candidate/exploration"
  fi
  awk -f "$here/compare.awk" "$@" || return 1
  printf 'complete=1 failures=0\n'
}

main "$@"
