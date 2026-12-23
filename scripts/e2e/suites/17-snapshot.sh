#!/usr/bin/env bash
# A damaged snapshot field must not disturb unrelated measurements.
snapshot_suite() {
  local E2E_VAULT="$E2E_ROOT/snapshots" snap output key
  mkdir -p "$E2E_VAULT/.memovault"
  snap="$E2E_VAULT/.memovault/health-snap.log"
  printf '%s\n' 'ts=2026-12-01T00:00:00Z window_mode=rolling_168h notes_total=3 recall_hit_rate=-1 recall_7d=08 cite_7d=oops read_7d=1.5 use_rate=-1 orphan_pct=20 kind_other_pct=-1 wide_query_7d=4 capture_after_miss_7d=999999999999999999999 skill_reuse=-3 moc_count=1 moc_count=2' > "$snap"
  output="$(e2e_mm health)"
  assert_eq 12 "$(printf '%s\n' "$output" | grep -c '^delta_')" "all snapshot fields preserved"
  check_metrics "$output" delta_notes_total=-3 delta_recall_hit_rate=0 delta_recall_7d=- \
    delta_cite_7d=- delta_read_7d=- delta_use_rate=0 delta_orphan_pct=-20 \
    delta_kind_other_pct=0 delta_wide_query_7d=-4 delta_capture_after_miss_7d=- \
    delta_skill_reuse=- delta_moc_count=- window_mode=rolling_168h
  assert_contains "$output" "hint=orphan_baseline_changed" "orphan method change flagged"
  output="$(e2e_mm stats)"
  assert_eq 0 "$(printf '%s\n' "$output" | grep -c '^hint=orphan_baseline_changed$')" "orphan comparison restored"
  assert_eq 12 "$(printf '%s\n' "$output" | grep -c '^delta_.*=0$')" "valid next snapshot restores every delta"
  printf '%s\n' 'notes_total=2 window_mode=rolling_168h window_mode=old recall_7d=10' >> "$snap"
  output="$(e2e_mm health)"
  check_metrics "$output" delta_notes_total=-2 delta_recall_7d=- delta_orphan_pct=-
  assert_exit_nonzero "no dynamic shell evaluation in health" grep -E '^[[:space:]]*eval[[:space:]]' "$E2E_REPO/scripts/lib/obs.sh"
}
snapshot_suite
