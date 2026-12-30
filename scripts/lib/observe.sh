#!/usr/bin/env bash
# Read the ledger once. No temporary copy of user data, even on error.
mm_observe_problem() {
  if [ "$json" = 1 ]; then
    printf '{"schema_version":1,"status":"%s"}\n' "$1"
  else
    printf 'schema_version=1\nstatus=%s\n' "$1"
  fi
  return 1
}

mm_observe_window() {
  local start="$1" finish="$2"
  set -- -f "$MM_ROOT/lib/trace.awk"
  if [ "$reuse" = 1 ]; then set -- -f "$MM_ROOT/lib/reuse.awk" "$@"; fi
  printf '%s\n' "$data" | LC_ALL=C awk -v reuse="$reuse" -v start="$start" -v finish="$finish" -v cutoff="$now" \
    -f "$MM_ROOT/lib/window.awk" "$@"
}

mm_observe() {
  local reuse=0 json=0 compare=0 group="" ledger data now epoch boundary earliest current previous=""
  local usage="usage: observe [--reuse] [--compare previous] [--group-by agent|origin] [--json]"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --reuse) [ "$reuse" = 0 ] || mm_die "$usage"; reuse=1; shift ;;
      --json) [ "$json" = 0 ] || mm_die "$usage"; json=1; shift ;;
      --compare)
        [ "$compare" = 0 ] && [ "${2:-}" = previous ] || mm_die "$usage"
        compare=1; shift 2 ;;
      --group-by)
        [ -z "$group" ] || mm_die "$usage"
        case "${2:-}" in agent|origin) group="$2" ;; *) mm_die "$usage" ;; esac
        shift 2 ;;
      *) mm_die "$usage" ;;
    esac
  done

  # Physical resolution enters each directory. Check traversal first, but
  # always validate a linked metadata directory before trusting its target.
  case "$MM_VAULT" in *[[:cntrl:]]*) mm_observe_problem unsafe; return 1 ;; esac
  if [ -d "$MM_VAULT" ] && [ ! -x "$MM_VAULT" ]; then
    mm_observe_problem unreadable; return 1
  fi
  mm_path_root || { mm_observe_problem unsafe; return 1; }
  local meta="$MM_VAULT/.memovault"
  if [ ! -L "$meta" ] && [ -d "$meta" ] && [ ! -x "$meta" ]; then
    mm_observe_problem unreadable; return 1
  fi
  mm_path_resolve "$meta" >/dev/null || { mm_observe_problem unsafe; return 1; }
  ledger="$(mm_obs_ledger_path)"
  if [ ! -L "$ledger" ] && [ -e "$ledger" ] && [ ! -f "$ledger" ]; then
    mm_observe_problem unreadable; return 1
  fi
  mm_path_resolve "$ledger" >/dev/null || { mm_observe_problem unsafe; return 1; }
  [ -e "$ledger" ] || { mm_observe_problem missing; return 1; }
  [ -f "$ledger" ] && [ -r "$ledger" ] || { mm_observe_problem unreadable; return 1; }
  epoch="$(date -u +%s)" || return 1
  now="$(mm_obs_epoch_utc "$epoch")" || return 1
  boundary="$(mm_obs_epoch_utc "$((epoch-604800))")" || return 1
  earliest="$(mm_obs_epoch_utc "$((epoch-1209600))")" || return 1
  data="$(cat 2>/dev/null < "$ledger")" || { mm_observe_problem unreadable; return 1; }
  current="$(mm_observe_window "$boundary" "$now")" || return 1
  if [ "$compare" = 1 ]; then
    previous="$(mm_observe_window "$earliest" "$boundary")" || return 1
  fi
  printf '%s\n' "$current" "---" "$previous" |
    LC_ALL=C awk -v reuse="$reuse" -v json="$json" -v compare="$compare" -v group="$group" \
      -v now="$now" -v boundary="$boundary" -v earliest="$earliest" -f "$MM_ROOT/lib/report.awk"
}
