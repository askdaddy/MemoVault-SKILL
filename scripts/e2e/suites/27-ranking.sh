#!/usr/bin/env bash
# Public CLI checks for protection, graph admission and stable truncation.
ranking_paths() {
  e2e_mm recall "$@" | sed -n 's|^path=brain/\([^ ]*\)\.md title=.*|\1|p' | paste -sd ' ' -
}

ranking_prefixes() {
  local all k
  all="$(e2e_mm recall "$1" --limit 100)" || return 1
  assert_eq 0 "$(printf '%s\n' "$all" | cut -d' ' -f1 | sort | uniq -d | wc -l | tr -d ' ')" "unique paths for $1"
  for k in 1 3 5 10; do
    assert_eq "$(printf '%s\n' "$all" | head -n "$k")" "$(e2e_mm recall "$1" --limit "$k")" "prefix $k for $1"
  done
}

ranking_suite() {
  local E2E_VAULT="$E2E_ROOT/ranking" dir name i all before
  cp -R "$HERE/fixtures/ranking" "$E2E_VAULT"
  dir="$E2E_VAULT/brain/lab"
  assert_eq 'lab/Entrance lab/A lab/B lab/C lab/Reverse lab/D' "$(ranking_paths GatewayTest77 --limit 10)" "hot neighbor, reverse slot and displaced tail"
  assert_eq 'lab/Entrance' "$(ranking_paths GatewayTest77 --no-graph)" "off returns only the literal hit"
  ranking_prefixes GatewayTest77
  printf 'SoloCold [[A]]\n' > "$dir/Cold.md"
  printf 'SoloTie [[B]]\n' > "$dir/Tie.md"
  printf 'SoloIn\n' > "$dir/Inbound.md"
  printf '[[Inbound]]\n' > "$dir/Other.md"
  printf 'SoloNone\n' > "$dir/Alone.md"
  assert_eq 'lab/Cold lab/A' "$(ranking_paths SoloCold)" "cold direct hit"
  assert_eq 'lab/Tie lab/B' "$(ranking_paths SoloTie)" "equal heat"
  assert_eq 'lab/Inbound lab/Other' "$(ranking_paths SoloIn)" "only incoming"
  assert_eq 'lab/Alone' "$(ranking_paths SoloNone)" "isolated"
  assert_eq '' "$(ranking_paths NoSuchEntry)" "no entry"
  mkdir -p "$E2E_VAULT/bin"
  printf '%s\n' '#!/usr/bin/env bash' 'case "$*" in *"brain "*"*.md "*"-print") echo scan >> "$SCAN_LOG" ;; esac' 'exec "$REAL_FIND" "$@"' > "$E2E_VAULT/bin/find"
  chmod +x "$E2E_VAULT/bin/find"
  local REAL_FIND SCAN_LOG="$E2E_VAULT/scans"
  REAL_FIND="$(command -v find)"
  : > "$SCAN_LOG"
  SCAN_LOG="$SCAN_LOG" REAL_FIND="$REAL_FIND" PATH="$E2E_VAULT/bin:$PATH" e2e_mm recall GatewayTest77 --no-graph >/dev/null
  assert_eq '' "$(cat "$SCAN_LOG")" "off skips the relation inventory"
  SCAN_LOG="$SCAN_LOG" REAL_FIND="$REAL_FIND" PATH="$E2E_VAULT/bin:$PATH" e2e_mm recall GatewayTest77 >/dev/null
  assert_eq 'scan' "$(cat "$SCAN_LOG")" "one inventory for graph recall"

  # A hotter neighbor should beat the first unprotected hit, even when
  # more than three full-text hits qualify. Duplicate words add no tier.
  for name in E F G H; do
    printf 'PlainWord Both Query [[A]]\n' > "$dir/$name.md"
  done
  assert_eq 'lab/E lab/A lab/F' "$(ranking_paths PlainWord --limit 3)" "only first ordinary hit protected"
  assert_eq 'lab/E lab/A lab/F' "$(ranking_paths 'PlainWord PlainWord' --limit 3)" "repeated term is not a multi-token hit"
  assert_eq 'lab/E lab/F lab/G lab/A lab/H' "$(ranking_paths 'Both Query')" "three protected, fourth competes"
  ranking_prefixes 'Both Query'
  printf '%s\n' --- 'updated: 2099-01-01' --- 'prefixRESTORE_ID RESTORE_ID2 x-v1.2 v1.20 ExactNameExtra [[A]]' > "$dir/Near.md"
  printf 'RESTORE_ID ExactName v1.2X\n(v1.2) [[A]]\n' > "$dir/True.md"
  assert_eq 'lab/True lab/A lab/Near' "$(ranking_paths RESTORE_ID)" "identifier boundaries"
  assert_eq 'lab/True lab/A lab/Near' "$(ranking_paths v1.2)" "version, later occurrence and literal dot"
  assert_eq '' "$(ranking_paths restore_id)" "case-sensitive literal"
  assert_eq 'lab/Near lab/True' "$(ranking_paths v1.2 --no-graph)" "off keeps full-text recency"
  mkdir -p "$E2E_VAULT/brain/other"
  printf '%s\n' --- 'title: ExactName' --- '[[A]]' > "$dir/Match.md"
  printf '%s\n' --- 'title: Alternate' --- 'ExactName [[A]]' > "$E2E_VAULT/brain/other/ExactName.md"
  assert_eq 'lab/Match other/ExactName lab/A' "$(ranking_paths ExactName --limit 3)" "exact title and stem before near names"
  printf '%s\n' --- 'title: ExactName' --- '[[A]]' > "$dir/Second.md"
  assert_eq 'lab/Match lab/Second other/ExactName lab/A' "$(ranking_paths ExactName --limit 4)" "same title, distinct paths"
  printf 'ExactName\n' > "$dir/FilenameOnly.md"
  assert_eq '' "$(ranking_paths FilenameOnly)" "a filename alone creates no match"

  # The last graph slot can precede a weak full-text hit. Reserve only
  # that slot, keep the second incoming path in the tail and retain B.
  printf 'Mixed123 [[A]] [[B]] [[C]] [[D]]\n' > "$dir/Run1.md"
  printf 'Mixed123\n' > "$dir/Run2.md"
  printf '%s\n' --- 'heat: evergreen' 'updated: 2099-01-01' --- 'xMixed123' > "$dir/Run3.md"
  printf '[[Run1]]\n' > "$dir/Back1.md"
  printf '[[Run1]]\n' > "$dir/Back2.md"
  assert_eq 'lab/Run1 lab/Run2 lab/A lab/Back1 lab/Run3 lab/C lab/D lab/B lab/Back2' \
    "$(ranking_paths Mixed123 --limit 10)" "one slot, weak full text preserved, displaced tail retained"
  printf 'Mixed123 [[A]]\n' > "$dir/Run1.md"
  assert_eq 'lab/Run1 lab/Run2 lab/A lab/Back1 lab/Run3' "$(ranking_paths Mixed123)" "existing incoming path fills the quota"

  # One contribution per seed. A mutual link counts as outgoing and an
  # already matched note stays full text. Ignore unresolved and hidden paths.
  printf 'PairWord [[Repeat]] [[Repeat]] [[Repeat]] [[Shared]] [[SecondSeed]] [[FirstSeed]] [[Missing]] [[Twin]] [[_lab-MOC]] [[Raw]] [[Snippet]] [[Archive]]\n' > "$dir/FirstSeed.md"
  printf 'PairWord [[Shared]]\n' > "$dir/SecondSeed.md"
  printf '[[FirstSeed]]\n' > "$dir/Repeat.md"
  printf '%s\n' --- 'heat: evergreen' --- '[[FirstSeed]]' > "$dir/Shared.md"
  for name in lab other; do printf 'Ambiguous\n' > "$E2E_VAULT/brain/$name/Twin.md"; done
  printf 'Map\n' > "$dir/_lab-MOC.md"
  printf '%s\n' --- 'kind: raw' --- > "$dir/Raw.md"
  printf '%s\n' --- 'kind: snippet' --- > "$dir/Snippet.md"
  printf '%s\n' --- 'status: superseded' --- > "$dir/Archive.md"
  assert_eq 'lab/FirstSeed lab/Shared lab/Repeat lab/SecondSeed' "$(ranking_paths PairWord --limit 10)" "support precedes repeated edges and filters"
  assert_contains "$(ranking_paths PairWord --include-superseded)" 'lab/Archive' "explicit archive opt-in"
  assert_contains "$(tail -2 "$E2E_VAULT/.memovault/ledger.log" | head -1)" ':1:foof ' "mutual, direct and repeated sources"
  printf 'StableSeed\n' > "$dir/Stable.md"
  for name in Last Middle Early; do printf '[[Stable]]\n' > "$dir/$name.md"; done
  before="$(ranking_paths StableSeed)"
  assert_eq 'lab/Stable lab/Early lab/Last lab/Middle' "$before" "stable path order for incoming links"
  for name in Early Middle Last; do mv "$dir/$name.md" "$E2E_VAULT/$name"; done
  for name in Early Middle Last; do mv "$E2E_VAULT/$name" "$dir/$name.md"; done
  assert_eq "$before" "$(ranking_paths StableSeed)" "creation order does not affect admission"

  for i in 1 2 3 4 5 6; do printf 'LargePool\n' > "$dir/Seed$i.md"; done
  printf '[[Raw]] [[Snippet]] [[Archive]] [[_lab-MOC]]\n' >> "$dir/Seed1.md"
  for ((i=1;i<=55;i++)); do
    printf '[[Leaf%d]]\n' "$i" >> "$dir/Seed1.md"
    printf 'Leaf\n' > "$dir/Leaf$i.md"
  done
  printf '[[Seed5]]\n' > "$dir/Fifth.md"
  printf '[[Seed6]]\n' > "$dir/Sixth.md"
  all="$(ranking_paths LargePool --limit 100)"
  assert_eq 56 "$(printf '%s\n' "$all" | awk '{print NF}')" "six full text plus fifty eligible neighbors"
  assert_contains "$all" 'lab/Fifth' "last eligible seed gets a turn"
  assert_contains "$all" 'lab/Leaf49' "excluded targets consume no pool slots"
  case " $all " in *' lab/Sixth '*|*' lab/Leaf50 '*) e2e_fail "seed or neighbor cap" ;; *) e2e_pass "seed and neighbor caps" ;; esac
  ranking_prefixes LargePool
}
ranking_suite
