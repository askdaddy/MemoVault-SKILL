#!/usr/bin/env bash
# Sourced by run.sh. Uses E2E_PHASE=shell.
# Top-level asserts; must not call exit (run.sh sources this file).
# Preflight contract (spec §4.3): runtime=shell mode=fs vault=... search=rg|grep forced=0

out="$(e2e_mm preflight 2>/dev/null || true)"
assert_contains "$out" "runtime=shell" "preflight runtime ($E2E_PHASE)"
assert_contains "$out" "vault=$E2E_VAULT" "preflight vault ($E2E_PHASE)"
# Transitional fields kept for one minor version; assert they still print.
assert_contains "$out" "mode=fs" "preflight mode=fs transitional ($E2E_PHASE)"
assert_contains "$out" "forced=0" "preflight forced=0 ($E2E_PHASE)"

# Two independent processes, a shared directory, and no desktop or network.
doctor_suite() {
  local dir="$E2E_ROOT/doctor" shared="$E2E_ROOT/doctor/共享 = notes" out tool rc
  mkdir -p "$dir/bin" "$dir/a" "$dir/b"
  for tool in obsidian curl gh jq; do
    printf '%s\n' '#!/bin/sh' 'echo attempted >> "$PROBE_LOG"' 'exit 1' > "$dir/bin/$tool"
    chmod +x "$dir/bin/$tool"
  done
  local PATH="$dir/bin:$PATH"
  export PROBE_LOG="$dir/calls"
  "$dir/bin/obsidian" || true
  assert_file "$PROBE_LOG" "doctor sentinel is observable"
  : > "$PROBE_LOG"
  assert_exit_nonzero "reject doctor arguments" "$E2E_MM" doctor bad
  assert_exit_nonzero "doctor reports missing vault" env AGENT_MEMO_VAULT="$shared" "$E2E_MM" doctor
  assert_eq no "$([ -e "$shared" ] && echo yes || echo no)" "doctor never creates vault"
  mkdir "$shared"
  out="$(AGENT_MEMO_VAULT="$shared" "$E2E_MM" doctor)"; rc=$?
  assert_eq 0 "$rc" "doctor succeeds offline"
  assert_contains "$out" "vault=$shared" "doctor preserves literal path"
  assert_contains "$out" 'vault_state=ready' "doctor ready"
  assert_eq "" "$(ls -A "$shared")" "doctor leaves empty vault unchanged"
  assert_eq "" "$(cat "$PROBE_LOG")" "doctor skips network and registration"
  (cd "$dir/a" && HOME="$dir/a" AGENT_MEMO_VAULT="$shared" "$E2E_MM" new ops Guide --kind atom --body details &&
    HOME="$dir/a" AGENT_MEMO_VAULT="$shared" "$E2E_MM" new eng Task --kind atom --body 'mvsharedtoken [[Guide]]') >/dev/null
  out="$(cd "$dir/b" && HOME="$dir/b" AGENT_MEMO_VAULT="$shared" "$E2E_MM" recall mvsharedtoken)"
  assert_contains "$out" 'title=Guide' "second caller sees linked knowledge"
  assert_contains "$out" 'title=Task' "second caller sees shared source"
  assert_eq "" "$(HOME="$dir/b" AGENT_MEMO_VAULT="$dir/other" "$E2E_MM" recall mvsharedtoken)" "separate vault is isolated"
  if [ ! -d "$shared/daily" ]; then mkdir "$shared/daily"; fi
  mv "$shared/daily" "$dir/saved"
  ln -s "$dir/b" "$shared/daily"
  assert_exit_nonzero "doctor rejects external directory" env AGENT_MEMO_VAULT="$shared" "$E2E_MM" doctor
  unset PROBE_LOG
}
doctor_suite
