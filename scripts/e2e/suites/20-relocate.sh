#!/usr/bin/env bash
# Agent A and B are separate CLI processes with independent HOME directories.
relocate_suite() {
  local E2E_VAULT="$E2E_ROOT/shared" home_a="$E2E_ROOT/agent-a" home_b="$E2E_ROOT/agent-b"
  local a b expected="$E2E_ROOT/expected" graph
  mkdir -p "$home_a" "$home_b"
  HOME="$home_a" e2e_mm new ops Restore --kind atom --body "restore-fact" >/dev/null
  HOME="$home_a" e2e_mm new eng Task --kind atom --body 'task-needle [restore](../ops/Restore.md#part)' >/dev/null
  a="$E2E_VAULT/brain/eng/Task.md"
  b="$E2E_VAULT/brain/ops/Restore.md"
  assert_contains "$(HOME="$home_b" e2e_mm recall task-needle)" "title=Restore" "second agent recalls neighbor"
  assert_eq 'brain/eng/Task.md' "$(HOME="$home_b" e2e_mm backlinks Restore)" "second agent traces source"
  HOME="$home_a" e2e_mm rename Restore Recovery
  HOME="$home_a" e2e_mm move Recovery brain/ref/
  assert_contains "$(cat "$a")" '../ref/Recovery.md#part' "moving target updates incoming link"
  HOME="$home_a" e2e_mm move Task brain/eng/archive/
  assert_contains "$(HOME="$home_b" e2e_mm read Task)" '../../ref/Recovery.md#part' "moving source updates outgoing link"
  assert_eq 'brain/eng/archive/Task.md' "$(HOME="$home_b" e2e_mm backlinks Recovery)" "second agent follows new paths"
  assert_contains "$(HOME="$home_b" e2e_mm recall task-needle)" "title=Recovery" "second agent recalls renamed target"
  assert_eq '' "$(e2e_mm unresolved)" "round trip has no missing references"
  e2e_mm move Task brain/eng/
  e2e_mm move Recovery brain/ops/
  e2e_mm rename Recovery Restore
  assert_contains "$(cat "$a")" '../ops/Restore.md#part' "source round trip"
  printf '%s\r\n' --- 'title: Restore' 'aliases: [Res]' 'x: [[Restore]]' --- > "$b"
  printf '%s' '[[Restore]] [self](Restore.md)' >> "$b"
  byte_fixture() {
    printf '中文\t%s\r\n' "[[$1|view]] [[$1#h|label]] [[Res]] [[brain/ops/$1.md]]"
    printf '%s\r\n' '`[[Restore]]` https://example.org/Restore.md [[Restore Drill]]' \
      '```' '[[Restore]] [same](../ops/Restore.md)' '```'
    printf '%s' "[X](../ops/$2.md#h \"keep\") [X](<../ops/$2.md>)"
  }
  byte_fixture Restore Restore > "$a"
  touch "$E2E_VAULT/brain/ops/Restore Drill.md"
  graph="$(e2e_mm orphans)"
  e2e_mm rename Restore '新名 [draft]'
  byte_fixture '新名 [draft]' '新名%20%5Bdraft%5D' > "$expected"
  assert_eq 0 "$(cmp -s "$a" "$expected"; echo $?)" "source exact bytes including CRLF and no final newline"
  b="$E2E_VAULT/brain/ops/新名 [draft].md"
  assert_grep '^title: 新名 \[draft\]' "$b" "new title"
  assert_grep '^x: \[\[Restore\]\]' "$b" "unrelated metadata unchanged"
  assert_contains "$(cat "$b")" '[[新名 [draft]]] [self](新名%20%5Bdraft%5D.md)' "self links"
  assert_eq "$graph" "$(e2e_mm orphans)" "same orphan set"
  assert_eq '' "$(e2e_mm unresolved)" "no introduced breaks"
  assert_exit_nonzero "occupied target" e2e_mm move Task 'brain/ops/新名 [draft].md'
  assert_eq 0 "$(cmp -s "$a" "$expected"; echo $?)" "conflict changes no bytes"
  e2e_mm move Task brain/eng/Task.md
  assert_file "$a" "same path is a no-op"
  touch "$E2E_VAULT"/brain/{eng,ops}/Twin.md
  printf '%s\n' '[[Twin]]' > "$a"
  assert_exit_nonzero "reject affected ambiguous link" e2e_mm rename brain/eng/Twin.md Different
  printf '%s\n' '[[brain/eng/Twin]] [[brain/ops/Twin]] [[Missing]]' > "$a"
  e2e_mm rename brain/eng/Twin.md Different
  assert_eq '[[brain/eng/Different]] [[brain/ops/Twin]] [[Missing]]' "$(cat "$a")" "only intended identity changes"
  assert_eq 0 "$(find "$E2E_VAULT" -name 'relocate.*' | wc -l | tr -d ' ')" "no staging leftovers"
}

# Define the expected tree without using the scanner or any of its offsets.
relocate_tree() {
  local root="$1" name="$2" folder="$3" to="$4" back="$5"
  mkdir -p "$root/x" "$root/$folder"
  {
    printf "$fmt" --- 'title: A' 'meta: [[B]] [go](B.md)' '---  ' \
      '> ```md' '> [[B]] [go](B.md) [[CodeOnly]]' '> ```' \
      '> ~~~' '> [[B]] [go](B.md) [[CodeOnly]]' '> ~~~' \
      '`[[B]] [go](B.md)` \[[B]]' "[ orphan [go]($to) [[$name]]"
    printf '%s' "[label]($to#part \"title\") [[$name#part|keep]] [[Short]]"
  } > "$root/x/A.md"
  {
    printf "$fmt" --- "title: $name" 'aliases: [Short]' $'---\t'
    printf '%s' "[home]($back#start) [[A]]"
  } > "$root/$folder/$name.md"
}

relocate_boundaries() {
  local E2E_VAULT eol fmt expected op
  for eol in LF CRLF; do
    fmt='%s\n'; [ "$eol" = CRLF ] && fmt='%s\r\n'
    E2E_VAULT="$E2E_ROOT/boundary-$eol"
    expected="$E2E_ROOT/expected-$eol"
    relocate_tree "$E2E_VAULT/brain" B x B.md A.md
    relocate_tree "$expected/rename" C x C.md A.md
    relocate_tree "$expected/move" C ref ../ref/C.md ../x/A.md
    assert_eq '' "$(e2e_mm unresolved)" "$eol quoted code creates no missing edges"
    e2e_mm rename B C || e2e_fail "$eol rename"
    assert_eq 0 "$(diff -r "$expected/rename" "$E2E_VAULT/brain" >/dev/null; echo $?)" "$eol rename exact tree"
    e2e_mm move C brain/ref/ || e2e_fail "$eol move"
    assert_eq 0 "$(diff -r "$expected/move" "$E2E_VAULT/brain" >/dev/null; echo $?)" "$eol move exact tree"
    assert_eq "$(cat "$expected/move/ref/C.md")" "$(e2e_mm read Short)" "$eol alias still resolves"
  done

  E2E_VAULT="$E2E_ROOT/unclosed"
  mkdir -p "$E2E_VAULT/brain/x"
  printf '%s\n' --- Body 'title: This body must stay.' > "$E2E_VAULT/brain/x/B.md"
  printf '%s' '[[B]] [go](B.md)' > "$E2E_VAULT/brain/x/A.md"
  cp -R "$E2E_VAULT/brain" "$E2E_ROOT/prior-brain"
  assert_exit_nonzero "refuse unclosed frontmatter" e2e_mm rename B C
  assert_eq 0 "$(diff -r "$E2E_ROOT/prior-brain" "$E2E_VAULT/brain" >/dev/null; echo $?)" "unclosed header preserves tree"

  printf '%s\r\n' --- 'title: B # keep this comment' --- > "$E2E_VAULT/brain/x/B.md"
  cp -R "$E2E_VAULT/brain" "$E2E_ROOT/comment-tree"
  assert_exit_nonzero "refuse inline title comments" e2e_mm rename B C
  assert_eq 0 "$(diff -r "$E2E_ROOT/comment-tree" "$E2E_VAULT/brain" >/dev/null; echo $?)" "preserve title comment and links"
  printf '%s\r\n' --- "title: 'B # literal'" --- > "$E2E_VAULT/brain/x/B.md"
  e2e_mm rename B C || e2e_fail "quoted hash is part of the title"
  assert_grep '^title: C' "$E2E_VAULT/brain/x/C.md" "rename quoted hash"

  for op in new rename; do
    E2E_VAULT="$E2E_ROOT/special-$op"
    if [ "$op" = new ]; then
      e2e_mm new x '[Q1] report' --body QuarterNeedle >/dev/null
    else
      e2e_mm new x Before --body QuarterNeedle >/dev/null
      e2e_mm rename Before '[Q1] report'
    fi
    assert_grep "^title: '\\[Q1\\] report'$" "$E2E_VAULT/brain/x/[Q1] report.md" "$op quotes YAML title"
    assert_contains "$(e2e_mm recall --json QuarterNeedle)" '"title":"[Q1] report"' "$op canonical display title"
    assert_contains "$(e2e_mm read '[Q1] report')" 'QuarterNeedle' "$op canonical lookup"
  done
  e2e_mm rename '[Q1] report' "[Q1] O'Brien"
  assert_grep "^title: '\\[Q1\\] O''Brien'$" "$E2E_VAULT/brain/x/[Q1] O'Brien.md" "YAML apostrophe escaping"
  assert_contains "$(e2e_mm recall --json QuarterNeedle)" "\"title\":\"[Q1] O'Brien\"" "apostrophe round trip"
}

relocate_failures() {
  local E2E_VAULT="$E2E_ROOT/faults" bin="$E2E_ROOT/inject" a b rc report stage
  mkdir -p "$bin" "$E2E_VAULT/brain/eng"
  a="$E2E_VAULT/brain/eng/A.md"
  b="$E2E_VAULT/brain/eng/B.md"
  printf '[[B]]' > "$a"; printf 'original' > "$b"
  cat > "$bin/cp" <<'SH'
#!/usr/bin/env bash
case "$FAULT:$*" in
  prepare:*before/*) exit 1 ;;
  edit:*pending) printf 'external' > "$AGENT_MEMO_VAULT/brain/eng/A.md" ;;
esac
exec /bin/cp "$@"
SH
  cat > "$bin/mv" <<'SH'
#!/usr/bin/env bash
case "$FAULT:$*" in
  middle:*retired|blocked:*retired|blocked:*restore*) exit 1 ;;
  interrupt:*retired) kill -TERM "$PPID"; exit 1 ;;
esac
exec /bin/mv "$@"
SH
  chmod +x "$bin/cp" "$bin/mv"
  fault_run() {
    rc=0
    report="$(PATH="$bin:$PATH" FAULT="$1" e2e_mm rename B C 2>&1)" || rc=$?
    assert_eq 1 "$rc" "fail closed on $1"
  }
  printf 'original\000unsafe' > "$b"
  assert_exit_nonzero "refuse binary source" e2e_mm rename B C
  printf 'original' > "$b"
  fault_run prepare
  assert_eq 'original' "$(cat "$b")" "preparation failure keeps original"
  fault_run edit
  assert_eq 'external' "$(cat "$a")" "keep independent edit"
  printf '[[B]]' > "$a"
  fault_run middle
  assert_eq '[[B]]' "$(cat "$a")" "rollback changed link"
  assert_eq 'original' "$(cat "$b")" "rollback source"
  assert_exit_nonzero "no residual destination" test -e "$E2E_VAULT/brain/eng/C.md"
  fault_run blocked
  assert_contains "$report" "recovery required" "failed rollback names recovery area"
  stage="$(find "$E2E_VAULT/.memovault" -type d -name 'relocate.*' | head -1)"
  assert_file "$stage/manifest" "protected recovery manifest"
  assert_eq '[[B]]' "$(cat "$stage/before/brain/eng/A.md")" "intact recovery copy"
  cp "$stage/before/brain/eng/A.md" "$a"
  assert_eq 'brain/eng/A.md' "$(e2e_mm backlinks B)" "recovery copies excluded from graph"
  fault_run interrupt
  assert_contains "$report" "recovery required" "interruption provides instructions"
  assert_eq 2 "$(find "$E2E_VAULT/.memovault" -type d -name 'relocate.*' | wc -l | tr -d ' ')" "retain both recovery areas"
  relocate_complete=yes
}
relocate_complete=no
relocate_suite
relocate_boundaries
relocate_failures
assert_eq yes "$relocate_complete" "relocation suite complete"

# Relocation edits the original target spans only. Recompute the positions
# with a new command after each move, including the no-newline final line.
evidence_move_suite() {
  local E2E_VAULT="$E2E_ROOT/evidence-move" a b back result expected
  mkdir -p "$E2E_VAULT/brain"/{ops,lab}
  a="$E2E_VAULT/brain/lab/Pilot.md"
  b="$E2E_VAULT/brain/ops/Plan.md"
  expected="$E2E_ROOT/evidence-expected"
  printf '%s\r\n' --- 'title: Plan' 'custom: unchanged' --- > "$b"
  move_body() {
    printf '%s\r\n' --- 'tags: [keep]' --- "- supports | [[$1#part|guide]] | Observed 8 | 9."
    printf '%s' "- example | [same label]($2#step) | Trial 2 used Plan."
  }
  move_body Plan ../ops/Plan.md > "$a"
  e2e_mm move Pilot brain/lab/archive/ >/dev/null
  a="$E2E_VAULT/brain/lab/archive/Pilot.md"
  move_body Plan ../../ops/Plan.md > "$expected"
  assert_eq yes "$(if cmp -s "$expected" "$a"; then echo yes; fi)" "move source preserves evidence bytes"
  assert_contains "$(e2e_mm links --json --explain Pilot)" '"from":"brain/lab/archive/Pilot.md","to":"brain/ops/Plan.md"' "new source"
  e2e_mm move Plan brain/ref/ >/dev/null
  move_body Plan ../../ref/Plan.md > "$expected"
  assert_eq yes "$(if cmp -s "$expected" "$a"; then echo yes; fi)" "move target preserves reason and fragment"
  e2e_mm rename Plan Revised >/dev/null
  move_body Revised ../../ref/Revised.md > "$expected"
  assert_eq yes "$(if cmp -s "$expected" "$a"; then echo yes; fi)" "rename preserves original reason and CRLF"
  printf '%s\r\n' --- 'title: Revised' 'custom: unchanged' --- > "$expected"
  assert_eq yes "$(if cmp -s "$expected" "$E2E_VAULT/brain/ref/Revised.md"; then echo yes; fi)" "only the target title changes"
  back="$(e2e_mm backlinks --json --explain Revised)"
  assert_contains "$back" '"from":"brain/lab/archive/Pilot.md","to":"brain/ref/Revised.md"' "new canonical pair"
  assert_contains "$back" '"relation":"supports","reason":"Observed 8 | 9."' "Wiki evidence after relocation"
  assert_contains "$back" '"relation":"example","reason":"Trial 2 used Plan."' "Markdown evidence after relocation"
  touch "$E2E_VAULT/brain/ref/Occupied.md"
  assert_exit_nonzero "rename conflict" e2e_mm rename Revised Occupied
  assert_eq "$back" "$(e2e_mm backlinks --json --explain Revised)" "conflict preserves all evidence"
}
evidence_move_suite
