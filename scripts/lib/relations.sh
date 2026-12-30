#!/usr/bin/env bash
# Relation v1. Only trusted inventory entries are opened by the scanner.
# Emit vault-relative paths. A second field maps internal symlinks to their
# physical target so that a link followed by ".." has filesystem semantics.
mm_relation_files() {
  local dir file real
  for dir in "$MM_VAULT/brain" "$MM_VAULT/daily"; do
    [ -d "$dir" ] || continue
    mm_path_tree "$dir"
    find -H "$dir" \( -type f -name '*.md' -o -type l \) -print |
      while IFS= read -r file; do
        if [ -L "$file" ]; then
          real="$(mm_path_resolve "$file")" || exit 1
          printf '%s\t%s\n' "${file#"$MM_VAULT"/}" "${real#"$MM_VAULT"/}"
        else
          printf '%s\n' "${file#"$MM_VAULT"/}"
        fi
      done || return 1
  done
}

mm_relations() {
  if [ -n "$MM_REL_DIR" ] && [ -n "${1:-}" ]; then
    LC_ALL=C MV_ROOT="$MM_VAULT" MV_LOOKUP="$1" awk -F '\t' '
      ("name:" $1)==("name:" ENVIRON["MV_LOOKUP"]) {
        if ($2=="?") {print "memovault: ambiguous note. Use a vault-relative path" > "/dev/stderr"; exit 1}
        print ENVIRON["MV_ROOT"] "/" $2; exit
      }' "$MM_REL_DIR/names"
    return $?
  fi
  mm_relation_files | LC_ALL=C MV_CATALOG="" MV_ROOT="$MM_VAULT" MV_LOOKUP="${1:-}" \
    awk -f "$MM_ROOT/lib/relations.awk"
}

# Reject an unknown schema before passing records to any consumer.
mm_check_relations() {
  LC_ALL=C awk -F '\t' '$1 != "v1" || NF < 11 {exit 1}' "$1"
}

# Shared only within a single command, including all queries in one eval.
MM_REL_DIR=""
mm_rel_cleanup() {
  [ -n "$MM_REL_DIR" ] || return 0
  rm -f "$MM_REL_DIR/files" "$MM_REL_DIR/names" "$MM_REL_DIR/rows" "$MM_REL_DIR/display" "$MM_REL_DIR/proof"
  rmdir "$MM_REL_DIR"
}

mm_rel_prepare() {
  [ -z "$MM_REL_DIR" ] || return 0
  MM_REL_DIR="$(mktemp -d)" || mm_die "cannot allocate relation view"
  trap mm_rel_cleanup EXIT
  if [ "${MM_EXPLAIN:-0}" = 1 ]; then
    : > "$MM_REL_DIR/proof" || mm_die "cannot stage link evidence"
  fi
  : > "$MM_REL_DIR/names" &&
    mm_relation_files > "$MM_REL_DIR/files" &&
    LC_ALL=C MV_ROOT="$MM_VAULT" MV_LOOKUP="" MV_CATALOG="$MM_REL_DIR/names" MV_PROOF="$MM_REL_DIR/proof" \
      awk -v exploring="${1:-0}" -v explain="${MM_EXPLAIN:-0}" -f "$MM_ROOT/lib/relations.awk" < "$MM_REL_DIR/files" > "$MM_REL_DIR/rows" &&
    mm_check_relations "$MM_REL_DIR/rows" || mm_die "cannot build complete relation view"
}

# Project exact identities. Text fields remain data throughout.
mm_rel_project() {
  LC_ALL=C MV_OP="$1" MV_NOTE="${2:-}" awk -F '\t' '
    BEGIN { op=ENVIRON["MV_OP"]; note=ENVIRON["MV_NOTE"] }
    function plain(s) {
      gsub(/%09/,"\t",s); gsub(/%0D/,"\r",s); gsub(/%25/,"%",s)
      return s
    }
    function diagnose() {
      print "memovault: " $9 " reference in " $2 " at byte " $4 > "/dev/stderr"
    }
    op=="links" && $2!=note {next}
    $9=="unsafe" || $9=="ambiguous" {
      if (op=="links" || op=="missing") diagnose()
      if ($9=="unsafe") next
    }
    op=="missing" && $9=="missing" && !seen[$6]++ {print plain($6)}
    op=="links" && ($9=="missing" || $9=="resolved" || $9=="ambiguous") {
      key=($9=="resolved" ? "file:" $10 : "raw:" $6)
      if (!(key in display)) order[++count]=key
      else if (wiki[key] || $3!="wiki") next
      wiki[key]=($3=="wiki")
      display[key]=(wiki[key] || $9!="resolved" ? plain($6) : $10) (length($8) ? "#" plain($8) : "")
    }
    $9!="resolved" || $2==$10 {next}
    op=="out" && $2==note && !seen[$10]++ {print $10}
    op=="in" && $10==note && !seen[$2]++ {print $2}
    $2 ~ /^brain\// && $10 ~ /^brain\// {
      if (op=="count" && $10==note && !seen[$2]++) total++
      if (op=="covered" && !seen[$10]++) total++
    }
    END {
      if (op=="links") for (i=1;i<=count;i++) print display[order[i]]
      if (op=="count" || op=="covered") print total+0
    }
  ' "$MM_REL_DIR/rows"
}

# Inputs are the two existing rank lists, the optional evidence stream and
# the already truncated results on stdin. A disabled graph has no view.
mm_explain() {
  local proof=/dev/null
  [ -z "$MM_REL_DIR" ] || proof="$MM_REL_DIR/proof"
  # An optional graph-off list selects a positional summary instead of JSON.
  LC_ALL=C MV_OP="$1" MV_NOTE="$2" awk -F '\t' -v details=1 -v paired="${5:+1}" \
    -f "$MM_ROOT/lib/output.awk" "$3" "$4" "$proof" ${5:+"$5"} -
}

# Explicit exploration reuses the eligible identity and neighbor inventory
# from related, with no feature scoring and no search or ledger writes.
mm_explore() {
  local ref="" hops=0 MM_EXPLAIN=0 tmp
  local usage="usage: explore <note> --hops 2 --explain"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --hops)
        [ "$hops" = 0 ] && [ "${2:-}" = 2 ] || mm_die "$usage"
        hops=2; shift 2 ;;
      --explain)
        [ "$MM_EXPLAIN" = 0 ] || mm_die "$usage"
        MM_EXPLAIN=1; shift ;;
      -*|/*|'') mm_die "$usage" ;;
      *)
        [ -z "$ref" ] && mm_path_syntax "$1" || mm_die "$usage"
        ref="$1"; shift ;;
    esac
  done
  [ -n "$ref" ] && [ "$hops" = 2 ] && [ "$MM_EXPLAIN" = 1 ] || mm_die "$usage"
  [ -d "$MM_VAULT/brain" ] && [ ! -L "$MM_VAULT/brain" ] || mm_die "explore: inaccessible brain"
  tmp="$(mm_path_physical "${TMPDIR:-/tmp}")" || mm_die "explore: invalid temporary root"
  case "$tmp/" in "$MM_PHYSICAL"|"$MM_PHYSICAL/"*) mm_die "explore: temporary root inside vault" ;; esac
  # Do not relay filenames from traversal or parser diagnostics.
  (mm_explore_view "$ref") 2>/dev/null || mm_die "explore: unavailable source or incomplete view"
}

mm_explore_view() {
  local ref="$1" file nulls
  mm_rel_prepare 1
  # BSD awk silently truncates a line at NUL, shifting every later offset.
  # Only stream regular Markdown from the already checked brain tree.
  nulls="$(find "$MM_VAULT/brain" -type f -name '*.md' -exec cat {} + |
    LC_ALL=C tr -cd '\000' | wc -c)" && [ "$nulls" -eq 0 ] || return 1
  # Only a literal inventory path or a unique catalog identity is valid.
  # Never resolve a bare name through a filesystem alias at the vault root.
  case "$ref" in
    */*) file="$ref"; [[ "$file" = *.md ]] || file="$file.md" ;;
    *)
      file="$(mmfs_find_note "$ref" 2>/dev/null)" || mm_die "explore: unavailable source"
      file="${file#"$MM_VAULT"/}" ;;
  esac
  LC_ALL=C MV_ROOT="$MM_VAULT" MV_NOTE="$file" awk -F '\t' \
    -v related=1 -v batch=1 -v exploring=1 -f "$MM_ROOT/lib/output.awk" \
    -f "$MM_ROOT/lib/related.awk" -f "$MM_ROOT/lib/explore.awk" \
    "$MM_REL_DIR/files" "$MM_REL_DIR/rows" "$MM_REL_DIR/proof"
}
