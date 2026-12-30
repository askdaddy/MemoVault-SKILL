#!/usr/bin/env bash
# Exercise the public reuse report on disposable, synthetic events only.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -e env.sh || -L env.sh ]]; then
  echo 'Refusing to run with a vault override in env.sh' >&2
  exit 1
fi
scratch=$(mktemp -d "${TMPDIR:-/tmp}/reuse.XXXXXXXX")
trap 'find "$scratch" -depth -delete' EXIT
export AGENT_MEMO_VAULT="$scratch"
cp -R scripts/e2e/fixtures/reuse/brain "$scratch/"
ledger="$scratch/.memovault/ledger.log"
sample="$scratch/sample"
mm() { ./scripts/memovault.sh "$@"; }
check() {
  local label=$1 field
  shift
  mm observe --reuse > "$scratch/report"
  for field in "$@"; do
    grep -Fxq "current.$field" "$scratch/report" || {
      echo "FAIL $label expected $field" >&2
      exit 1
    }
  done
  echo "PASS $label"
}

# A is common. B and D only appear with graph expansion.
mm recall --json --trace q.a --paired ProbeU46X >/dev/null
check display display_only_7d=3 added_cite_rate=unavailable comparable_cites_7d=0
mm cite brain/lab/A.md --trace q.a >/dev/null
check common direct_cites_7d=1 comparable_cites_7d=1 added_cite_rate=0
mm read brain/lab/B.md --trace q.a >/dev/null
check read read_only_7d=1 display_only_7d=1 added_cites_7d=0
mm cite brain/lab/B.md --trace q.a >/dev/null
# Pin all four events to the same second and repeat the last two.
awk 'NR==1 { t=$1 } { $1=t; print } NR>2 { print }' "$ledger" > "$sample"
cp "$sample" "$ledger"
check multiple read_7d=2 cite_7d=3 comparable_reads_7d=1 comparable_cites_7d=2 \
  direct_cites_7d=1 added_cite_rate=50 graph_added_cites_7d=1 cited_attempts_7d=1 added_attempts_7d=1
sed -n '2p' "$sample" > "$ledger"
head -1 "$sample" >> "$ledger"
check premature cite_7d=1 comparable_cites_7d=0
sed '2,$s/q\.a/q.b/' "$sample" > "$ledger"
check cross-attempt cite_7d=3 comparable_cites_7d=0
# Change only the encoded directory or basename, keeping the original titles.
sed '2,$s/6c6162/6c6163/' "$sample" > "$ledger"
check wrong-directory cite_7d=3 comparable_cites_7d=0
sed '2,$s/2e6d64/532e6d64/' "$sample" > "$ledger"
check renamed cite_7d=3 comparable_cites_7d=0
sed '1s/ts=[^ ]*/ts=2000-01-01T00:00:00Z/' "$sample" > "$ledger"
check expired cite_7d=3 comparable_cites_7d=0
cp "$sample" "$ledger"
head -1 "$sample" >> "$ledger"
check collision tracked_exposures_7d=0 comparable_cites_7d=0

# Damage one dimension at a time. Exact path uses must survive.
for edit in 's/:p1:[^ ]*//' 's/obs=2/obs=9/' 's/1\.none/2.none/' \
  's/1\.none/0.none/' 's/,0\.untyped/,1.untyped/' 's/,0\.untyped\.0\.2 / /' \
  's/1\.none/99999999999999999999.none/'; do
  sed "$edit" "$sample" > "$ledger"
  check "$edit" cite_exposures_7d=2 comparable_cites_7d=0 added_cite_rate=unavailable
done
sed 's/,0\.untyped/,?.untyped/' "$sample" > "$ledger"
check partial missing_ranks_7d=1 comparable_cites_7d=1 added_cite_rate=0
sed 's/:foi:/:fo:/' "$sample" > "$ledger"
check source unknown_added_cites_7d=1 fulltext_added_cites_7d=0 graph_added_cites_7d=0
sed 's/untyped\.0\.2 /untyped.0.1 /' "$sample" > "$ledger"
check evidence evidence_id_unknown_7d=2 comparable_cites_7d=2
# A query containing a forged pair cannot upgrade a version-one call.
sed 's/trace=q\.a/trace=q.b/;s/obs=2:\([^ ]*\) q=/obs=1:unknown:0.12.0:1:foi q=x obs=2:\1 /' \
  "$sample" > "$ledger"
cat "$sample" >> "$ledger"
check mixed unpaired_7d=1 paired_calls_7d=1 cite_exposures_7d=4 comparable_cites_7d=2

# No edges. A protected exact match displaces another full-text match.
: > "$ledger"
mm recall --paired --trace q.c Signal46 >/dev/null
mm cite brain/lab/Signal46.md --trace q.c >/dev/null
check protected fulltext_added_cites_7d=1 graph_added_cites_7d=0 displaced_7d=1
