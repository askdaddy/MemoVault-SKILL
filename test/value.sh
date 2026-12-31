#!/usr/bin/env bash
# Black-box acceptance for #56. All votes here are synthetic.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C
umask 077
work=$(mktemp -d /tmp/mv-value-test.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
export AGENT_MEMO_VAULT="$work/caller"
mkdir -p "$AGENT_MEMO_VAULT/.memovault"
echo sentinel > "$AGENT_MEMO_VAULT/.memovault/ledger.log"
v=scripts/e2e/value.sh
f=scripts/e2e/fixtures/value
small="$f/calibration"
layers="$f/layers"
out="$work/out"
fail() { echo "FAIL $*" >&2; exit 1; }
has() { grep -Fq "$1" "$out" || fail "missing $1"; }
refuse() {
  local rc=0
  "$@" > "$work/rejected" 2> "$work/error" || rc=$?
  [ "$rc" = 2 ] && [ ! -s "$work/rejected" ] && grep -Eq '^value=unavailable reason=[a-z_]+$' "$work/error" ||
    fail "expected a bounded error from $2"
}
snapshot() {
  find "$AGENT_MEMO_VAULT" "$f" -type f -exec cksum {} + | sort
}
snapshot > "$work/before"
: > "$work/none"

# Six distinct pairs from 3 + 5 exposures. No method, direction ID or
# historical answer may be carried along with the curated text.
"$v" blind "$small" 73191 > "$work/blind"
"$v" blind "$small" 73191 | cmp - "$work/blind"
awk -F '\t' 'NF!=5 || $2!="u" NR {exit 1} END{if(NR!=6)exit 1}' "$work/blind"
awk 'tolower($0) ~ /score|rank|tag|tint|empty|unknown|holdout|brain\/|\.md|\[\[/ {exit 1}' "$work/blind"
"$v" key "$small" 73191 > "$work/key"
awk -F '\t' '$3=="drift" && $4=="s" && $5=="v" {found++} END{exit(found!=1)}' "$work/key"
echo 'PASS blind packet and separate key'

# Change just one manifest field or family. Each mismatch must fail closed.
cp -R "$layers" "$work/input"
input="$work/input"
for column in 5 6 7 8 9; do
  awk -F '\t' -v c="$column" 'BEGIN{OFS=FS} NR==2 {if(c<7) sub(/^./,"9",$c);else $c="other"}1' \
    "$layers/frames.tsv" > "$input/frames.tsv"
  refuse "$v" blind "$input" 73191
done
sed '3d' "$layers/frames.tsv" > "$input/frames.tsv"
refuse "$v" blind "$input" 73191
cp "$layers/frames.tsv" "$input/"
sed '3s/tune/holdout/' "$layers/tasks.tsv" > "$input/tasks.tsv"
refuse "$v" blind "$input" 73191
cp "$layers/tasks.tsv" "$input/"
for hint in '[[DO_NOT_COPY]]' 'rank=1' 'answer: DO_NOT_COPY' 'brain/private.md'; do
  printf 'x\t%s\n' "$hint" > "$input/extracts.tsv"
  cat "$layers/extracts.tsv" >> "$input/extracts.tsv"
  refuse "$v" blind "$input" 73191
  if grep -q DO_NOT_COPY "$work/error"; then fail "leaked hint"; fi
done
echo 'PASS snapshot, graph, eligibility, exclusions, budget, missing arm, split and hint controls'

# Independent totals from x,y / z / empty versus w,x,y / v / q.
# Link positives x,w,z. Help positives x,z. v remains unknown.
"$v" score "$small" 73191 "$small"/{first,second,arbiter}.tsv > "$out"
has 'review=link items=6 paired=6 agreement=4/6 disagreement=2/6 adjudicated=1 resolved=5'
has 'axis=link slice=all budget=fixed arm=A trials=3 shown=3 hit=2/3 useful=2/9 upper=2/9'
has 'axis=link slice=all budget=fixed arm=B trials=3 shown=5 hit=1/3 useful=2/9 upper=3/9'
has 'axis=link slice=all budget=equal arm=B trials=3 shown=3 hit=1/3 useful=2/3 upper=3/3 known=2/3 pending=1 misleading=0/3'
has 'axis=link slice=all budget=natural arm=B trials=3 shown=5 hit=1/3 useful=2/5 upper=3/5 known=4/5 pending=1 misleading=1/5'
has 'delta=link slice=all budget=natural gained=1 lost=1 net=0 low=0 high=1'
has 'delta=help slice=all budget=equal gained=0 lost=1 net=-1 low=-1 high=0'
has 'decision=withhold axis=link'
has 'decision=withhold axis=help'
has 'review_items=5 seconds=unavailable'
sort -r "$small/first.tsv" > "$work/reordered"
"$v" score "$small" 73191 "$work/reordered" "$small"/{second,arbiter}.tsv | cmp - "$out"
cat "$small/first.tsv" "$small/first.tsv" > "$work/repeated"
sed '1s/misleading/invented/' "$small/first.tsv" > "$work/invalid"
for votes in "$work/repeated" "$work/invalid" "$layers/first.tsv" "$small/second.tsv"; do
  refuse "$v" score "$small" 73191 "$votes" "$small"/{second,arbiter}.tsv
done
refuse "$v" score "$small" 73192 "$small"/{first,second,arbiter}.tsv
"$v" score "$small" 73191 "$work/none" "$work/none" "$work/none" > "$out"
has 'paired=0 agreement=unavailable(empty_denominator)'
has 'gained=0 lost=0 net=0 low=-1 high=3'
echo 'PASS three budgets, dual judgments, disagreement, stale inputs and missing votes'

"$v" score "$layers" 73191 "$layers"/{first,second,arbiter}.tsv > "$out"
has 'trials=7 items=8'
has 'axis=link slice=tune budget=natural arm=A trials=4 shown=3 hit=3/4 useful=3/3'
has 'directions=2 pairs=1 review_items=2 seconds=40'
has 'slice=isolated budget=natural arm=B trials=1 shown=0 hit=0/1 useful=unavailable(empty_denominator)'
has 'delta=link slice=holdout budget=equal gained=2 lost=0 net=2 low=2 high=2'
has 'decision=adopt axis=link equal_low=2 leave_family_low=1 precision_safe=1 misleading_safe=1'
echo 'PASS repeated and reverse exposures, shared unknown and held-out positive control'

# Independent adoption controls. Only the first two families can gain.
cp "$layers/extracts.tsv" "$input/"
scenario() {
  local variant="$1" who
  cp "$layers/frames.tsv" "$layers/tasks.tsv" "$input/"
  case "$variant" in
    single) sed 's/pigment/fruit/' "$layers/tasks.tsv" > "$input/tasks.tsv" ;;
    extra) sed -e 's/d,f$/d,e,f/' -e 's/g	j$/g	h,j/' "$layers/frames.tsv" > "$input/frames.tsv" ;;
    harm) sed 's/g	j$/g	j,b/' "$layers/frames.tsv" > "$input/frames.tsv" ;;
    dilute) sed -e 's/d,f$/d,f,b/' -e 's/g	j$/g	j,a,b/' -e '/^show	B	c7/s/k	l$/k	l,a,b/' \
      "$layers/frames.tsv" > "$input/frames.tsv" ;;
    empty) awk -F '\t' 'BEGIN{OFS=FS}$1=="show"{$6="-"}1' "$layers/frames.tsv" > "$input/frames.tsv" ;;
  esac
  "$v" key "$input" 985342 > "$work/keys"
  for who in one two; do
    awk -F '\t' -v who="$who" -v variant="$variant" '
      BEGIN {OFS=FS}
      {grade=($5~/^[dfj]$/ ? "useful" : "weak")
       if(variant=="harm" && $5=="b") grade="misleading"
       if(variant=="dilute" && $5=="l") grade="useful"
       print $1,$2,"link",who,grade,2,"Synthetic check"}' "$work/keys" > "$work/$who"
  done
  "$v" score "$input" 985342 "$work/one" "$work/two" "$work/none" > "$out"
}
scenario single
has 'decision=do_not_adopt axis=link equal_low=2 leave_family_low=0'
scenario extra
has 'delta=link slice=holdout budget=natural gained=2 lost=0 net=2'
has 'decision=do_not_adopt axis=link equal_low=0'
scenario harm
has 'decision=do_not_adopt axis=link equal_low=2 leave_family_low=1 precision_safe=1 misleading_safe=0'
scenario dilute
has 'decision=do_not_adopt axis=link equal_low=2 leave_family_low=1 precision_safe=0 misleading_safe=1'
scenario empty
has 'decision=unavailable(no_common_budget) axis=link'
snapshot | cmp - "$work/before"
echo 'PASS single-family, expansion, harm, precision and empty-budget controls, inputs and caller unchanged'
