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
  mm_relation_files | LC_ALL=C MV_ROOT="$MM_VAULT" MV_LOOKUP="${1:-}" \
    awk -f "$MM_ROOT/lib/relations.awk"
}

# Reject an unknown schema before passing records to any consumer.
mm_check_relations() {
  LC_ALL=C awk -F '\t' '$1 != "v1" || NF < 11 {exit 1}' "$1"
}
