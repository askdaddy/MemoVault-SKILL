#!/usr/bin/env bash
# A private vault-local snapshot allows byte checks, validation and recovery.
# The following helpers use the dynamically scoped variables of mm_relocate.

mm_move_scan() {
  local side="$1" moving="$2"
  LC_ALL=C MV_ROOT="$stage/$side" MV_LOOKUP="" MV_CATALOG="" \
    MV_OLD="$old" MV_KEYFILE="$stage/keys" \
    awk -v moving="$moving" -f "$MM_ROOT/lib/relations.awk" \
      < "$stage/$side.files" > "$stage/$side.rows" &&
    mm_check_relations "$stage/$side.rows"
}

mm_move_snapshot() {
  local rel link
  mkdir "$stage/before" || return 1
  mm_relation_files > "$stage/before.files" || return 1
  while IFS=$'\t' read -r rel link; do
    if [ -n "$link" ]; then
      [ "$link" != "$old" ] || { mm_log "a symlink depends on this note"; return 1; }
      continue
    fi
    mkdir -p "$stage/before/${rel%/*}" &&
      cp -p "$MM_VAULT/$rel" "$stage/before/$rel" || return 1
  done < "$stage/before.files"
  [ -f "$stage/before/$old" ] && mm_move_scan before 1 || return 1
  LC_ALL=C MV_STEP=plan MV_OLD="$old" MV_DEST="$new" \
    awk -f "$MM_ROOT/lib/rewrite.awk" "$stage/keys" "$stage/before.rows" > "$stage/edits" || return 1
  LC_ALL=C MV_OLD="$old" MV_DEST="$new" awk -F '\t' '
    BEGIN {OFS=FS}
    $1==ENVIRON["MV_OLD"] {$1=ENVIRON["MV_DEST"]}
    {print}
  ' "$stage/before.files" > "$stage/after.files" || return 1
  # Manifest entries are old and final paths. Only edited notes are installed.
  LC_ALL=C MV_OLD="$old" MV_DEST="$new" awk -F '\t' '
    BEGIN {OFS=FS; old=ENVIRON["MV_OLD"]; print old,ENVIRON["MV_DEST"]}
    $1!=old && !seen[$1]++ {print $1,$1}
  ' "$stage/edits" > "$stage/manifest"
}

mm_move_render() {
  local rel target size original proposed scalar
  scalar="${new##*/}"
  scalar="$(mmfs_yaml_title "${scalar%.md}")" || return 1
  cp -Rp "$stage/before" "$stage/after" || return 1
  mkdir -p "$stage/after/${new%/*}" || return 1
  while IFS=$'\t' read -r rel target; do
    original="$stage/before/$rel"
    proposed="$stage/after/$target"
    [ -w "$MM_VAULT/$rel" ] && [ -w "$MM_VAULT/${rel%/*}" ] || return 1
    if [ "$rel" != "$target" ]; then
      cp -p "$original" "$proposed" && rm "$stage/after/$rel" || return 1
    fi
    # Text tools do not agree on embedded NULs. Refuse to rewrite binary data.
    LC_ALL=C tr -d '\000' < "$original" | cmp -s "$original" - || return 1
    size="$(wc -c < "$original")" || return 1
    LC_ALL=C MV_SCALAR="$scalar" MV_STEP=render MV_SRC="$rel" MV_SIZE="$size" MV_OLD="$old" MV_DEST="$new" \
      awk -f "$MM_ROOT/lib/rewrite.awk" "$stage/edits" "$original" > "$proposed" || return 1
  done < "$stage/manifest"
  mm_move_scan after 0 || return 1
  # The inventory order is identical. Compare every occurrence, including
  # unresolved states, to catch new collisions or accidentally resolved links.
  LC_ALL=C MV_OLD="$old" MV_DEST="$new" awk -F '\t' '
    function mapped(p) {return p==ENVIRON["MV_OLD"] ? ENVIRON["MV_DEST"] : p}
    FILENAME==ARGV[1] {
      from[++n]=mapped($2); syntax[n]=$3; state[n]=$9; to[n]=mapped($10)
      label[n]=$7; fragment[n]=$8; next
    }
    {i++}
    $2!=from[i] || $3!=syntax[i] || $9!=state[i] || $10!=to[i] ||
      $7!=label[i] || $8!=fragment[i] {bad=1}
    END {exit (bad || n!=i)}
  ' "$stage/before.rows" "$stage/after.rows"
}

mm_move_unchanged() {
  local path="$MM_VAULT/$1"
  [ "$(mm_path_resolve "$path")" = "$path" ] &&
    cmp -s "$stage/before/$1" "$path"
}

mm_move_check() {
  local rel link
  [ ! -e "$dest" ] && [ ! -L "$dest" ] &&
    [ "$(mm_path_resolve "$dest")" = "$dest" ] || return 1
  mm_relation_files > "$stage/current" && cmp -s "$stage/before.files" "$stage/current" || return 1
  while IFS=$'\t' read -r rel link; do
    [ -n "$link" ] || mm_move_unchanged "$rel" || return 1
  done < "$stage/before.files"
}

mm_move_commit() {
  local rel target path
  mkdir -p "${dest%/*}" || return 1
  while IFS=$'\t' read -r rel target; do
    path="$MM_VAULT/$target"
    cp -p "$stage/after/$target" "$stage/pending" || return 1
    mm_move_unchanged "$rel" && [ "$(mm_path_resolve "$path")" = "$path" ] || return 1
    if [ "$rel" != "$target" ]; then
      [ ! -e "$path" ] && [ ! -L "$path" ] || return 1
      if ! mv -n "$stage/pending" "$path"; then
        [ ! -e "$path" ] || retain=1
        return 1
      fi
      [ ! -e "$stage/pending" ] || return 1
    else
      if ! mv -f "$stage/pending" "$path"; then
        mm_move_unchanged "$rel" || retain=1
        return 1
      fi
    fi
    printf '%s\n' "$target" >> "$stage/applied" || { retain=1; return 1; }
    cmp -s "$path" "$stage/after/$target" || return 1
  done < "$stage/manifest"
  # Do not retire the original if any installed copy has changed meanwhile.
  while IFS= read -r target; do
    path="$MM_VAULT/$target"
    [ "$(mm_path_resolve "$path")" = "$path" ] && cmp -s "$path" "$stage/after/$target" || return 1
  done < "$stage/applied"
  mm_move_unchanged "$old" && mv "$file" "$stage/retired"
}

mm_move_rollback() {
  local target path failed=0 parent="${dest%/*}"
  [ -f "$file" ] || return 1
  while IFS= read -r target; do
    path="$MM_VAULT/$target"
    if [ "$(mm_path_resolve "$path")" != "$path" ] || ! cmp -s "$path" "$stage/after/$target"; then
      failed=1
    elif [ "$target" = "$new" ]; then
      mv "$path" "$stage/rejected" || failed=1
    else
      cp -p "$stage/before/$target" "$stage/restore" &&
        mv -f "$stage/restore" "$path" || failed=1
    fi
  done < "$stage/applied"
  while [ "$parent" != "$existing" ]; do
    rmdir "$parent" 2>/dev/null || break
    parent="${parent%/*}"
  done
  return "$failed"
}

mm_move_cleanup() {
  if [ "$retain" = 1 ]; then
    mm_log "recovery required. Stop writers and compare manifest, before/ and after/ in $stage"
  else
    rm -rf "$stage"
    [ "$made_meta" = 0 ] || rmdir "$meta" 2>/dev/null || true
  fi
}

mm_relocate() (
  local action="$1" ref="$2" to="$3" file dest clean old new existing
  local meta="$MM_VAULT/.memovault" made_meta=0 stage retain=0
  file="$(mmfs_locate "$ref")" && [ -f "$file" ] || mm_die "note not found: $ref"
  [ -n "$to" ] && mm_path_syntax "$to" || mm_die "invalid destination"
  if [ "$action" = rename ]; then
    clean="$(mmfs_sanitize_title "$to")"
    mm_path_component "$clean" || mm_die "invalid title"
    dest="${file%/*}/$clean.md"
  else
    case "$to" in /*) dest="$to" ;; *) dest="$MM_VAULT/$to" ;; esac
    mm_path_require "${dest%/}"
    if [[ "$to" == */ ]] || [ -d "$dest" ]; then dest="${dest%/}/${file##*/}"; fi
  fi
  dest="$(mm_path_resolve "$dest")" || mm_die "unsafe destination"
  old="${file#"$MM_VAULT"/}"
  new="${dest#"$MM_VAULT"/}"
  case "$old" in brain/*.md|daily/*.md) ;; *) mm_die "invalid note source" ;; esac
  case "$new" in brain/*.md|daily/*.md) ;; *) mm_die "expected a note path in brain or daily" ;; esac
  [ "$file" != "$dest" ] || { mm_log "path unchanged"; return 0; }
  [ ! -e "$dest" ] && [ ! -L "$dest" ] || mm_die "destination already exists"
  existing="${dest%/*}"
  while [ ! -e "$existing" ]; do existing="${existing%/*}"; done
  [ -d "$existing" ] && [ -w "$existing" ] || mm_die "cannot write destination"
  [ ! -L "$meta" ] && [ ! -L "$MM_VAULT/brain" ] && [ ! -L "$MM_VAULT/daily" ] ||
    mm_die "relocation requires physical note and metadata directories"
  umask 077
  if [ ! -d "$meta" ]; then mkdir "$meta" || mm_die "cannot create private staging area"; made_meta=1; fi
  stage="$(mktemp -d "$meta/relocate.XXXXXXXX")" || {
    [ "$made_meta" = 0 ] || rmdir "$meta" 2>/dev/null || true
    mm_die "cannot stage relocation"
  }
  trap mm_move_cleanup EXIT
  trap 'retain=1; exit 1' HUP INT TERM
  mm_move_snapshot && mm_move_render || mm_die "cannot safely preserve note references"
  : > "$stage/applied" && mm_move_check || mm_die "vault changed during relocation"
  if ! mm_move_commit; then
    mm_move_rollback || retain=1
    mm_die "relocation failed"
  fi
  mm_log "$action complete: $old -> $new"
)
