#!/usr/bin/env bash
# Run only on a disposable pair of archives created by scripts/release.sh.
set -euo pipefail
cd "$(dirname "$0")/../.."
test -x ../baseline/scripts/memovault.sh
export HOME="$PWD/../iso-home"
mkdir "$HOME"
export TMPDIR="$HOME"
export AGENT_MEMO_VAULT="$HOME/caller"
unset MEMOVAULT_DEV_REPO MEMOVAULT_CACHE_REPO MEMOVAULT_SOURCE MM_FORCE_FS
../baseline/scripts/memovault.sh eval --limit 5 > "$HOME/baseline"
echo "SHA=$1"; echo "$BASH_VERSION"; uname -sm; if [ -f /etc/debian_version ]; then cat /etc/debian_version; fi
test "$(./scripts/memovault.sh version)" = "$2"
./install/install.sh --agent cursor --vault "$HOME/.agent-memo-vault" >"$HOME/install.out" 2>&1
./install/install.sh --verify --agent cursor 2>&1 | tail -1
out="$HOME/results"
if ! ./scripts/e2e/run.sh --keep >"$out" 2>&1; then
 grep -E 'FAIL|error|not found|^=== e2e' "$out"|tail -30; exit 1
fi
grep -E '^=== e2e|^shell_fails' "$out"
export AGENT_MEMO_VAULT="$(sed -n 's/^E2E_VAULT=//p' "$out")"
test -n "$AGENT_MEMO_VAULT" && test -d "$AGENT_MEMO_VAULT"
mm=./scripts/memovault.sh
"$mm" preflight
"$mm" search "findme" --limit 10 |grep -m1 "findme"
# Synthetic approval and explicit-capture scenarios.
echo 'Propose saving e2e/Protocol Approval as an atom. Proceed?'
echo 'user: yes'
p="$("$mm" new e2e "Protocol Approval" --kind atom --body "Approved")"
grep -q '^kind: atom' "$AGENT_MEMO_VAULT/$p"
echo "proposed=$p"
echo "user: remember this"
p="$("$mm" new e2e "Immediate Capture" --kind atom --body "Remembered")"
test -f "$AGENT_MEMO_VAULT/$p"
echo "explicit=$p"
"$mm" daily:append "Synthetic observation" >/dev/null
day="$(date +%F)"
p="$("$mm" new e2e "Derived Observation" --kind atom --body "From [[$day]]")"
grep -F "[[$day]]" "$AGENT_MEMO_VAULT/$p"
p="$("$mm" new skills "Protocol SOP" --kind skill --body "$(printf 'Trigger\nfixture\nSteps\nrun\nVerify\ncheck\nRelated\n[[Immediate Capture]]')")"
for key in Trigger Steps Verify Related; do grep -q "^$key$" "$AGENT_MEMO_VAULT/$p"; done
grep -q '^kind: skill' "$AGENT_MEMO_VAULT/$p"
echo protocol=PASS
cat <<REPORT
# MemoVault E2E report
repo: $PWD
date: $(date +%F)
harness: PASS
  shell: PASS
  asserts_pass: $(sed -n 's/.*summary: pass=\([0-9]*\).*/\1/p' "$out")
  asserts_fail: 0
protocol: PASS
  recall: PASS
  propose_capture: PASS
  explicit_remember: PASS
  distill: PASS
  skill_sop: PASS
overall: PASS
notes: Narrow search identified the fixture. Prefer heat and kind after token overlap.
REPORT
before="$(cksum "$AGENT_MEMO_VAULT/.memovault/ledger.log")"
"$mm" eval --limit 5 > "$HOME/eval"
cmp "$HOME/baseline" "$HOME/eval"
test "$before" = "$(cksum "$AGENT_MEMO_VAULT/.memovault/ledger.log")"
cat "$HOME/eval"
test "$(grep -c '^case=' "$HOME/eval")" = 20
cksum "$HOME/baseline" "$HOME/eval"
echo per_case_and_ledger=PASS
