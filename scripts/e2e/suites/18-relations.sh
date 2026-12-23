#!/usr/bin/env bash
# Exercise the private interface without adding a public dump command.
relation_scan() (
  MM_ROOT="$1/scripts"
  MM_VAULT="$E2E_VAULT"
  mm_die() { echo "$*" >&2; exit 1; }
  . "$MM_ROOT/lib/path.sh"
  . "$MM_ROOT/lib/relations.sh"
  mm_path_root && mm_relations
)

relation_suite() {
  local E2E_VAULT="$E2E_ROOT/relations" rows="$E2E_ROOT/rows" a out
  mkdir -p "$E2E_VAULT"/{brain/{eng,ops},daily,templates}
  a="$E2E_VAULT/brain/eng/A.md"
  printf '%s\n' --- 'aliases: [短, Alt]' --- 'hi' > "$E2E_VAULT/brain/ops/Restore.md"
  touch "$E2E_VAULT/brain/ops/My Guide.md" "$E2E_VAULT/daily/Day.md" "$E2E_VAULT/templates/Hidden.md"
  printf '%s\r\n' --- 'meta: [[skip]]' --- '~~~' '' '[[skip]]' '~~~' \
    '`[[skip]]` ![[skip]] \[[skip]] ![img](skip.md)' > "$a"
  printf '中文\t%s\r\n%s' '[[Restore|恢复]] [恢复](../ops/Restore.md#check "title") [[短]] [[Day]]' \
    '[g](../ops/My%20Guide.md) [s](<../ops/My Guide.md>) [[Hidden]] [x](%2Fetc.md) [p](#f) [r][id]' >> "$a"
  relation_scan "$E2E_REPO" > "$rows"
  out="$(cut -f9 "$rows" | paste -sd ' ' -)"
  assert_eq 'resolved resolved resolved resolved resolved resolved missing unsafe ignored unsupported' "$out" "relation states and exclusions"
  assert_eq 'brain/ops/Restore.md' "$(awk -F '\t' 'NR==2 {print $10}' "$rows")" "source-relative target"
  local v src syntax lo hi raw rest
  while IFS=$'\t' read -r v src syntax lo hi raw rest; do
    [ "$lo" -lt "$hi" ] || continue
    assert_eq "${raw//%25/%}" "$(dd if="$a" bs=1 skip="$lo" count="$((hi-lo))" 2>/dev/null)" "byte span $lo"
  done < "$rows"
  if (
    . "$E2E_REPO/scripts/lib/relations.sh"
    awk '{print $0 "\tsid\ttid\ttype\torigin"}' "$rows" > "$rows.ext"
    sed 's/^v1/v2/' "$rows" > "$rows.bad"
    mm_check_relations "$rows" && mm_check_relations "$rows.ext" && ! mm_check_relations "$rows.bad"
  ); then e2e_pass "optional columns and schema rejection"; else e2e_fail "relation version" "invalid validation"; fi
  printf 'other' > "$E2E_VAULT/brain/eng/Restore.md"
  assert_exit_nonzero "ambiguous bare append" e2e_mm append Restore wrong
  assert_eq 'other' "$(e2e_mm read brain/eng/Restore.md)" "explicit disambiguation"
  assert_contains "$(e2e_mm read Alt)" "hi" "inline alias"
  assert_exit_nonzero "no explicit fallback" e2e_mm read brain/none/Restore.md
  assert_exit_nonzero "CLI parent still rejected" e2e_mm read brain/eng/../ops/Restore.md
  relation_complete=yes
}
relation_complete=no
relation_suite
assert_eq yes "$relation_complete" "relation assertions completed"

identity_suite() {
  local E2E_VAULT="$E2E_ROOT/identity" dir title='Runbook: Restore' ref op target other before
  dir="$E2E_VAULT/brain/x"
  mkdir -p "$dir"
  target="$dir/Restore.md"
  other="$dir/Runbook - Restore.md"
  printf '%s\n' --- "title: $title" 'aliases: [Recover]' --- body > "$target"
  printf 'different\n' > "$other"
  cp "$target" "$E2E_ROOT/pristine"
  before="$(cksum "$other" "$E2E_ROOT/pristine")"
  for ref in "$title" Restore Recover brain/x/Restore.md; do
    assert_eq "$(cat "$target")" "$(e2e_mm read "$ref")" "raw identity $ref"
  done
  assert_eq different "$(e2e_mm read 'Runbook - Restore')" "literal competing stem"
  for op in append prepend; do
    cp "$E2E_ROOT/pristine" "$target"
    assert_eq brain/x/Restore.md "$(e2e_mm "$op" "$title" marker)" "$op uses original title"
    assert_eq 1 "$(grep -cx marker "$target")" "one $op marker"
    assert_eq "$before" "$(cksum "$other" "$E2E_ROOT/pristine")" "$op preserves other files"
  done
  printf '%s\n' --- 'title: Restore' 'aliases: [Recover]' --- other > "$dir/Conflict.md"
  before="$(cksum "$dir"/*.md)"
  for ref in Restore Recover brain/missing/Restore.md; do
    assert_exit_nonzero "ambiguous or absent $ref" e2e_mm append "$ref" wrong
  done
  assert_eq "$before" "$(cksum "$dir"/*.md)" "failed writes preserve originals"
  assert_eq "$(cat "$target")" "$(e2e_mm read brain/x/Restore.md)" "explicit path wins"
}
identity_suite
