#!/usr/bin/env bash
# Use the private relation view only for existing files. Draft bytes travel
# through a bounded pipe. The final marker distinguishes EOF from read errors.
mm_related_input() {
  if [ "$1" = 1 ]; then
    head -c 16385 | od -An -v -tu1 || return 1
  fi
  printf 'done\n'
}

mm_related() {
  local limit=5 seen=0 draft=0 ref="" file="" tmp
  [ "${1:-}" = --json ] || mm_die "related: --json required"
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --limit)
        [ "$seen" = 0 ] && [[ "${2:-}" =~ ^[1-5]$ ]] || mm_die "related: expected one limit from 1 to 5"
        limit="$2"; seen=1; shift 2 ;;
      --draft)
        [ "$draft" = 0 ] && [ -z "$ref" ] || mm_die "related: select one source"
        draft=1; shift ;;
      -*|/*|'') mm_die "related: invalid option or reference" ;;
      *)
        [ "$draft" = 0 ] && [ -z "$ref" ] && mm_path_syntax "$1" || mm_die "related: invalid source"
        ref="$1"; shift ;;
    esac
  done
  [ "$draft" = 1 ] || [ -n "$ref" ] || mm_die "related: missing source"
  [ -d "$MM_VAULT/brain" ] && [ -r "$MM_VAULT/brain" ] && [ -x "$MM_VAULT/brain" ] ||
    mm_die "related: inaccessible brain"
  tmp="$(mm_path_physical "${TMPDIR:-/tmp}")" || mm_die "related: invalid temporary root"
  case "$tmp/" in "$MM_PHYSICAL/"*) mm_die "related: temporary root inside vault" ;; esac
  mm_rel_prepare
  if [ "$draft" = 0 ]; then
    file="$(mmfs_locate "$ref")" && [ -f "$file" ] || mm_die "related: missing or ambiguous source"
    file="${file#"$MM_VAULT"/}"
  fi
  mm_related_input "$draft" | LC_ALL=C MV_ROOT="$MM_VAULT" MV_NOTE="$file" \
    awk -F '\t' -v related=1 -v draft="$draft" -v limit="$limit" \
      -f "$MM_ROOT/lib/output.awk" -f "$MM_ROOT/lib/related.awk" \
      "$MM_REL_DIR/files" "$MM_REL_DIR/rows" -
}
