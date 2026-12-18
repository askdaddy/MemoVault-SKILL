#!/usr/bin/env bash
# lib/fs.sh - filesystem runtime layer for MemoVault.
# All functions operate on $MM_VAULT (set by memovault.sh). This is the only
# runtime layer in the shell-only runtime; the on-disk file is what humans
# browse in Obsidian. No emoji. Never write outside $MM_VAULT.

# Keep user text out of awk program strings and option parsing. JSON Lines
# is opt-in. A note can never provide its own trust level or source.
mmfs_json() {
  { cat && printf .; } |
    LC_ALL=C MV_OP="$1" MV_PATH="$2" MV_TITLE="${3:-}" MV_KIND="${4:-}" MV_HEAT="${5:-}" \
    awk -f "$MM_ROOT/lib/output.awk"
}

# Print today's date (ISO). Defined here so this lib is self-describing; the
# entry script also defines it and overrides nothing.
mmfs_today() { date +%Y-%m-%d; }

# Ensure vault + core folders exist.
mmfs_ensure_vault() {
  mm_path_require "$MM_VAULT/templates"
  mkdir -p "$MM_VAULT/brain" "$MM_VAULT/daily" "$MM_VAULT/templates"
}

# Sanitize a title into a filesystem-safe basename (keeps it readable).
mmfs_sanitize_title() {
  local t="$1"
  t="${t//$\// - }"      # no slashes
  t="${t//:/ -}"         # no colons (cross platform)
  # trim leading/trailing whitespace
  t="${t#"${t%%[![:space:]]*}"}"
  t="${t%"${t##*[![:space:]]}"}"
  printf '%s' "$t"
}

# Find a note by its title (filename stem) under brain/, then daily/.
# Prefer brain on name collision. Print path or empty.
mmfs_find_note() {
  local title; title="$(mmfs_sanitize_title "$1")"
  local hit=""
  mm_path_component "$title" || return 1
  if [ -d "$MM_VAULT/brain" ]; then
    while IFS= read -r -d '' hit; do
      [ "${hit##*/}" = "$title.md" ] || continue
      mm_path_resolve "$hit"
      return $?
    done < <(find -H "$MM_VAULT/brain" -type f -name '*.md' -print0 2>/dev/null)
  fi
  if [ -f "$MM_VAULT/daily/$title.md" ]; then
    mm_path_resolve "$MM_VAULT/daily/$title.md"
  fi
}

# Resolve a supplied title or path. An invalid path never falls back to a title.
mmfs_locate() {
  local arg="$1" path
  [ -n "$arg" ] || return 1
  case "$arg" in
    /*) path="$arg" ;;
    *) mm_path_syntax "$arg" || return 1; path="$MM_VAULT/$arg" ;;
  esac
  if [ -f "$path" ]; then
    mm_path_resolve "$path"
  elif [ -f "$path.md" ]; then
    mm_path_resolve "$path.md"
  elif [[ "$arg" != */* ]]; then
    mmfs_find_note "$arg"
  else
    return 1
  fi
}

# Build the canonical note path for a domain/title.
mmfs_note_path() {
  local domain="$1" title; title="$(mmfs_sanitize_title "$2")"
  printf '%s/brain/%s/%s.md' "$MM_VAULT" "$domain" "$title"
}

# Format a comma list "a, b, c" as a YAML list line value "[a, b, c]".
mmfs_yaml_list() {
  local raw="$1"
  raw="${raw#,}"; raw="${raw%,}"
  if [ -z "${raw//[[:space:]]/}" ]; then
    printf '[]'
    return
  fi
  printf '['
  local first=1
  IFS=',' read -ra parts <<<"$raw"
  for p in "${parts[@]}"; do
    p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
    [ -n "$p" ] || continue
    [ $first -eq 1 ] || printf ', '
    printf '%s' "$p"
    first=0
  done
  printf ']'
}

# Create a new note. Usage: mmfs_new <domain> <title> [tags_csv] [body] [kind]
mmfs_new() {
  local domain="$1" title="$2" tags="${3:-}" body="${4:-}" kind="${5:-}"
  [ -n "$domain" ] && [ -n "$title" ] || { mm_die "usage: new <domain> <title>"; }
  if [ -n "$kind" ]; then
    case "$kind" in
      raw|atom|scenario|persona|skill|snippet) ;;
      *) mm_die "invalid kind: $kind (raw|atom|scenario|persona|skill|snippet)" ;;
    esac
  fi
  mm_path_component "$domain" && mm_path_syntax "$title" || mm_die "invalid domain or title"
  local file; file="$(mmfs_note_path "$domain" "$title")"
  mm_path_component "$(mmfs_sanitize_title "$title")" || mm_die "invalid title"
  mm_path_require "$file"
  mmfs_ensure_vault || mm_die "cannot initialize vault"
  mkdir -p "$MM_VAULT/brain/$domain" || mm_die "cannot create domain"
  [ -f "$file" ] && mm_die "note already exists: $title ($file). Use append instead."
  local today; today="$(mmfs_today)"
  local title_clean; title_clean="$(mmfs_sanitize_title "$title")"
  local heat="seedling"
  case "$kind" in
    skill|snippet) heat="growing" ;;
  esac
  {
    printf -- '---\n'
    printf 'title: %s\n' "$title_clean"
    printf 'domain: %s\n' "$domain"
    [ -n "$kind" ] && printf 'kind: %s\n' "$kind"
    printf 'tags: %s\n' "$(mmfs_yaml_list "$tags")"
    printf 'heat: %s\n' "$heat"
    printf 'aliases: []\n'
    printf 'sources: []\n'
    printf 'created: %s\n' "$today"
    printf 'updated: %s\n' "$today"
    printf -- '---\n\n'
    printf '# %s\n\n' "$title_clean"
    if [ -n "$body" ]; then printf '%s\n' "$body"; fi
  } > "$file" || mm_die "cannot write note"
  mm_obs_action capture "${6:-}" "${7:-}" "title=$title_clean" "kind=${kind:--}" "domain=$domain" "op=new"
  printf '%s\n' "${file#"$MM_VAULT"/}"
}

# Distill a raw note into atom|scenario. Usage:
# mmfs_distill <raw-ref> <domain> <title> [--kind atom|scenario]
mmfs_distill() {
  local raw_ref="${1:-}" domain="${2:-}" title="${3:-}"
  shift 3 2>/dev/null || true
  local kind="atom"
  while [ $# -gt 0 ]; do
    case "$1" in
      --kind) kind="${2:-atom}"; shift 2 ;;
      *) shift ;;
    esac
  done
  [ -n "$raw_ref" ] && [ -n "$domain" ] && [ -n "$title" ] || \
    mm_die "usage: distill <raw-ref> <domain> <title> [--kind atom|scenario]"
  case "$kind" in
    atom|scenario) ;;
    *) mm_die "distill kind must be atom|scenario" ;;
  esac
  local raw_file raw_title title_clean dest
  raw_file="$(mmfs_locate "$raw_ref")"
  [ -n "$raw_file" ] && [ -f "$raw_file" ] || mm_die "raw not found: $raw_ref"
  raw_title="$(mmfs_get_prop "$raw_file" title)"
  [ -n "$raw_title" ] || raw_title="$(basename "$raw_file" .md)"
  title_clean="$(mmfs_sanitize_title "$title")"
  mmfs_new "$domain" "$title_clean" "" "See [[$raw_title]]." "$kind"
  dest="$(mmfs_note_path "$domain" "$title_clean")"
  mmfs_set_prop "$dest" sources "[$raw_title]"
  printf '\nDistilled to [[%s]]\n' "$title_clean" >> "$raw_file"
  mm_obs_log "event=distill" "from=$raw_title" "to=$title_clean"
  printf '%s\n' "${dest#"$MM_VAULT"/}"
}

# Mark old note superseded by new note. Usage: mmfs_supersede <old-ref> <new-ref>
mmfs_supersede() {
  local old_ref="${1:-}" new_ref="${2:-}"
  [ -n "$old_ref" ] && [ -n "$new_ref" ] || mm_die "usage: supersede <old-title> <new-title>"
  local old_file new_file old_title new_title today
  old_file="$(mmfs_locate "$old_ref")"
  new_file="$(mmfs_locate "$new_ref")"
  [ -n "$old_file" ] && [ -f "$old_file" ] || mm_die "old note not found: $old_ref"
  [ -n "$new_file" ] && [ -f "$new_file" ] || mm_die "new note not found: $new_ref"
  old_title="$(mmfs_get_prop "$old_file" title)"
  new_title="$(mmfs_get_prop "$new_file" title)"
  [ -n "$old_title" ] || old_title="$(basename "$old_file" .md)"
  [ -n "$new_title" ] || new_title="$(basename "$new_file" .md)"
  today="$(mmfs_today)"
  mmfs_set_prop "$old_file" status superseded
  mmfs_set_prop "$old_file" updated "$today"
  printf '\nSuperseded by [[%s]]\n' "$new_title" >> "$old_file"
  mmfs_set_prop "$new_file" supersedes "[$old_title]"
  mmfs_set_prop "$new_file" updated "$today"
  printf '\nSupersedes [[%s]]\n' "$old_title" >> "$new_file"
  mm_obs_log "event=supersede" "from=$old_title" "to=$new_title"
  printf 'superseded=%s by=%s\n' "$old_title" "$new_title"
}

# Normalize title for dedupe (lowercase, trim).
mmfs_norm_title() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//'
}

# Suggest near-duplicate notes. Usage: mmfs_dedupe <query-or-title> [--limit N]
mmfs_dedupe() {
  local q="${1:-}"; shift 2>/dev/null || true
  local limit=5
  while [ $# -gt 0 ]; do
    case "$1" in
      --limit) limit="${2:-5}"; shift 2 ;;
      *) shift ;;
    esac
  done
  [ -n "$q" ] || mm_die "usage: dedupe <query-or-title> [--limit N]"
  mmfs_ensure_vault
  [ -d "$MM_VAULT/brain" ] || return 0
  local qn kept=0 f title tn rel seen="" line fpath abs
  qn="$(mmfs_norm_title "$q")"
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    title="$(mmfs_get_prop "$f" title)"
    [ -n "$title" ] || title="$(basename "$f" .md)"
    tn="$(mmfs_norm_title "$title")"
    if [ "$tn" = "$qn" ] || { [ -n "$qn" ] && printf '%s' "$tn" | grep -Fq -- "$qn"; }; then
      rel="${f#"$MM_VAULT"/}"
      case "$seen" in *"|$title|"*) continue ;; esac
      seen="${seen}|$title|"
      printf 'path=%s title=%s reason=title_match\n' "$rel" "$title"
      kept=$((kept + 1))
      [ "$kept" -ge "$limit" ] && return 0
    fi
  done <<EOF
$(find "$MM_VAULT/brain" -type f -name '*.md' 2>/dev/null)
EOF
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    fpath="$(printf '%s\n' "$line" | awk -F: '
      {
        p=$1
        for (i=2; i<=NF; i++) {
          if (p ~ /\.md$/) { print p; exit }
          p=p ":" $i
        }
        print $1
      }')"
    abs="$MM_VAULT/$fpath"
    [ -f "$abs" ] || continue
    title="$(mmfs_get_prop "$abs" title)"
    [ -n "$title" ] || title="$(basename "$fpath" .md)"
    case "$seen" in *"|$title|"*) continue ;; esac
    seen="${seen}|$title|"
    printf 'path=%s title=%s reason=search_hit\n' "$fpath" "$title"
    kept=$((kept + 1))
    [ "$kept" -ge "$limit" ] && break
  done <<EOF
$(MM_SEARCH_OBS=0 mmfs_search "$q" --limit "$limit" 2>/dev/null || true)
EOF
}

mmfs_append() {
  local ref="$1" content="$2"
  local file; file="$(mmfs_locate "$ref")"
  [ -n "$file" ] && [ -f "$file" ] || mm_die "note not found: $ref"
  {
    printf '\n'
    printf '%s\n' "$content"
  } >> "$file" || mm_die "cannot append note"
  local t
  t="$(mmfs_get_prop "$file" title)"
  [ -n "$t" ] || t="$(basename "$file" .md)"
  mm_obs_action capture "${3:-}" "${4:-}" "title=$t" "kind=$(mmfs_get_prop "$file" kind)" "domain=$(mmfs_get_prop "$file" domain)" "op=append"
  printf '%s\n' "${file#"$MM_VAULT"/}"
}

# Insert content right after the closing frontmatter delimiter.
mmfs_prepend() {
  local ref="$1" content="$2"
  local file; file="$(mmfs_locate "$ref")"
  [ -n "$file" ] && [ -f "$file" ] || mm_die "note not found: $ref"
  local tmp; tmp="$(mktemp)"
  awk -v c="$content" '
    BEGIN { state = 0 }
    /^---[[:space:]]*$/ {
      print
      if (state == 0) { state = 1; next }
      if (state == 1) { printf "\n%s\n", c; state = 2; next }
    }
    { print }
  ' "$file" > "$tmp" || { rm -f "$tmp"; mm_die "prepend failed"; }
  mv "$tmp" "$file"
  printf '%s\n' "${file#"$MM_VAULT"/}"
}

mmfs_read() {
  local ref="$1"
  local file; file="$(mmfs_locate "$ref")"
  [ -n "$file" ] && [ -f "$file" ] || mm_die "note not found: $ref"
  local t k
  t="$(mmfs_get_prop "$file" title)"
  [ -n "$t" ] || t="$(basename "$file" .md)"
  k="$(mmfs_get_prop "$file" kind)"
  [ -n "$k" ] || k="-"
  if [ "$MM_JSON" = 1 ]; then
    mmfs_json read "${file#"$MM_VAULT"/}" < "$file" || return 1
  else
    cat "$file" || return $?
  fi
  mm_obs_access read "$ref" "$file" "$t" "$k" "${2:-}"
}

mmfs_daily_path() {
  printf '%s/daily/%s.md\n' "$MM_VAULT" "$(mmfs_today)"
}

mmfs_daily() {
  local f; f="$(mmfs_daily_path)"
  mm_path_require "$f"
  local today; today="$(mmfs_today)"
  mkdir -p "$(dirname "$f")"
  [ -f "$f" ] || {
    printf -- '---\ntitle: %s\ncreated: %s\n---\n\n# %s\n\n' "$today" "$today" "$today" > "$f"
  }
  cat "$f"
}

mmfs_daily_append() {
  local content="$1"
  local f; f="$(mmfs_daily_path)"
  mm_path_require "$f"
  mkdir -p "$(dirname "$f")"
  [ -f "$f" ] || mmfs_daily >/dev/null
  { printf '\n%s\n' "$content"; } >> "$f"
  printf '%s\n' "${f#"$MM_VAULT"/}"
}

# Read a single frontmatter property value (first match). Print value.
mmfs_get_prop() {
  local file="$1" name="$2"
  [ -f "$file" ] || return 0
  awk -v n="$name" '
    /^---[[:space:]]*$/ { c++; next }
    c == 1 && $0 ~ "^"n":" {
      sub("^"n":[[:space:]]*", "")
      print
      exit
    }
  ' "$file"
}

# Set or add a frontmatter property. Updates in place.
mmfs_set_prop() {
  local file="$1" name="$2" value="$3"
  [ -f "$file" ] || mm_die "set_prop: file not found: $file"
  local tmp; tmp="$(mktemp)"
  awk -v n="$name" -v v="$value" '
    BEGIN { state = 0; done = 0 }
    /^---[[:space:]]*$/ {
      if (state == 0) { print; state = 1; next }
      if (state == 1) {
        if (!done) print n ": " v
        print
        state = 2
        next
      }
      print
      next
    }
    state == 1 && $0 ~ "^"n":" { print n ": " v; done = 1; next }
    { print }
  ' "$file" > "$tmp" || { rm -f "$tmp"; mm_die "set_prop failed"; }
  mv "$tmp" "$file"
}

# Return 0 if note file passes search filters.
# Args: file domain kind heat include_raw include_superseded [include_snippet]
mmfs_search_file_ok() {
  local file="$1" want_domain="$2" want_kind="$3" want_heat="$4" include_raw="$5"
  local include_superseded="${6:-0}"
  local include_snippet="${7:-0}"
  local rel prop
  rel="${file#"$MM_VAULT"/}"
  case "$rel" in
    daily/*|.memovault/*) return 1 ;;
  esac
  if [ "$want_kind" = snippet ]; then
    include_snippet=1
  fi
  if [ "$include_raw" != 1 ]; then
    prop="$(mmfs_get_prop "$file" kind)"
    [ "$prop" = raw ] && return 1
  fi
  if [ "$include_snippet" != 1 ]; then
    prop="$(mmfs_get_prop "$file" kind)"
    [ "$prop" = snippet ] && return 1
  fi
  if [ "$include_superseded" != 1 ]; then
    prop="$(mmfs_get_prop "$file" status)"
    [ "$prop" = superseded ] && return 1
  fi
  if [ -n "$want_domain" ]; then
    prop="$(mmfs_get_prop "$file" domain)"
    [ "$prop" = "$want_domain" ] || return 1
  fi
  if [ -n "$want_kind" ]; then
    prop="$(mmfs_get_prop "$file" kind)"
    [ "$prop" = "$want_kind" ] || return 1
  fi
  if [ -n "$want_heat" ]; then
    prop="$(mmfs_get_prop "$file" heat)"
    [ -n "$prop" ] || prop="seedling"
    [ "$prop" = "$want_heat" ] || return 1
  fi
  return 0
}

# Return 0 if file is a domain MOC index. recall skips these; search does not.
mmfs_is_moc() {
  local file="$1" base tags tok
  [ -f "$file" ] || return 1
  base="$(basename "$file")"
  case "$base" in
    _*-MOC.md) return 0 ;;
  esac
  tags="$(mmfs_get_prop "$file" tags)"
  tags="$(printf '%s' "$tags" | tr '[],' '   ')"
  for tok in $tags; do
    [ "$tok" = moc ] && return 0
  done
  return 1
}

# Full-text search under brain/. Default excludes kind:raw, kind:snippet, and
# status:superseded.
# Flags: --limit N --domain D --kind K --heat H --include-raw --include-snippet
#        --include-superseded
mmfs_search() {
  local q="${1:-}"; shift 2>/dev/null || true
  local limit="" domain="" kind="" heat="" include_raw=0 include_superseded=0 include_snippet=0
  local trace="" parent=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --trace|--after-miss) mm_set_id "$1" "${2:-}"; shift 2 ;;
      --limit) limit="${2:-}"; shift 2 ;;
      --domain) domain="${2:-}"; shift 2 ;;
      --kind) kind="${2:-}"; shift 2 ;;
      --heat) heat="${2:-}"; shift 2 ;;
      --include-raw) include_raw=1; shift ;;
      --include-snippet) include_snippet=1; shift ;;
      --include-superseded) include_superseded=1; shift ;;
      *) shift ;;
    esac
  done
  mm_check_origin search
  [ -n "$q" ] || mm_die "usage: search <query> [--limit N] [--domain D] [--kind K] [--heat H] [--include-raw] [--include-snippet] [--include-superseded]"
  mmfs_ensure_vault
  if [ ! -d "$MM_VAULT/brain" ]; then
    mm_obs_maybe_log_search "$q" 0 "$trace" "$parent"
    return 0
  fi

  local raw="" line abs rel fpath kept=0 uniq=0 seen_files=""
  if command -v rg >/dev/null 2>&1; then
    raw="$(rg --no-heading -n -- "$q" "$MM_VAULT/brain" 2>/dev/null || true)"
  else
    raw="$(grep -rn -- "$q" "$MM_VAULT/brain" 2>/dev/null || true)"
  fi
  if [ -z "$raw" ]; then
    mm_obs_maybe_log_search "$q" 0 "$trace" "$parent"
    return 0
  fi

  local cache="" cache_hit ok
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    case "$line" in
      "$MM_VAULT"/*) rel="${line#"$MM_VAULT"/}" ;;
      *) rel="$line" ;;
    esac
    fpath="$(printf '%s\n' "$rel" | awk -F: '
      {
        p=$1
        for (i=2; i<=NF; i++) {
          if (p ~ /\.md$/) { print p; exit }
          p=p ":" $i
        }
        print $1
      }')"
    abs="$MM_VAULT/$fpath"
    [ -f "$abs" ] || continue

    cache_hit="$(printf '%s\n' "$cache" | awk -F'	' -v p="$abs" '$1==p { print $2; exit }')"
    if [ -n "$cache_hit" ]; then
      ok="$cache_hit"
    else
      if mmfs_search_file_ok "$abs" "$domain" "$kind" "$heat" "$include_raw" "$include_superseded" "$include_snippet"; then
        ok=1
      else
        ok=0
      fi
      cache="${cache}${abs}	${ok}
"
    fi
    [ "$ok" = 1 ] || continue
    case "$seen_files" in
      *"|$abs|"*) ;;
      *) seen_files="${seen_files}|$abs|"; uniq=$((uniq + 1)) ;;
    esac
    if [ "$MM_JSON" = 1 ]; then
      printf '%s' "${rel#"$fpath":}" | mmfs_json search "$fpath" || return 1
    else
      printf '%s\n' "$rel"
    fi
    kept=$((kept + 1))
    if [ -n "$limit" ] && [ "$kept" -ge "$limit" ]; then
      break
    fi
  done <<EOF
$raw
EOF
  mm_obs_maybe_log_search "$q" "$uniq" "$trace" "$parent"
}

# Heat rank: evergreen=3 growing=2 seedling/other=1
mmfs_heat_score() {
  case "$1" in
    evergreen) printf '3' ;;
    growing) printf '2' ;;
    *) printf '1' ;;
  esac
}

# Kind rank: persona|skill|scenario|atom=2, empty/other=1, raw|snippet=0
mmfs_kind_score() {
  case "$1" in
    persona|skill|scenario|atom) printf '2' ;;
    raw|snippet) printf '0' ;;
    *) printf '1' ;;
  esac
}

# Print wikilink targets from a note body (one title per line; strip aliases).
mmfs_wikilink_targets() {
  local file="$1"
  [ -f "$file" ] || return 0
  grep -oE '\[\[[^]]+\]\]' "$file" 2>/dev/null \
    | sed -E 's/^\[\[//; s/\]\]$//; s/\|.*//' \
    | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' \
    | grep -v '^$' || true
}

# Resolve title to vault-relative path under brain/, or empty.
mmfs_title_to_relpath() {
  local title="$1" hit
  hit="$(mmfs_locate "$title" 2>/dev/null || true)"
  if [ -n "$hit" ] && [ -f "$hit" ]; then
    printf '%s\n' "${hit#"$MM_VAULT"/}"
  fi
}

# Split a recall query into whitespace tokens (one per line). Empty tokens dropped.
mmfs_query_tokens() {
  printf '%s\n' "$1" | awk '{
    n = split($0, a, /[[:space:]]+/)
    for (i = 1; i <= n; i++) if (a[i] != "") print a[i]
  }'
}

# Ranked recall with optional one-hop graph expansion + simplified RRF.
# Query is token-OR: each whitespace token is a fixed-string match; notes are
# ranked by how many tokens hit, then existing RRF + heat/kind.
# Flags may appear before or after the query. Unknown --* is an error so
# `recall --limit 5 tokens` cannot log q=--limit.
# Flags: --limit N --no-graph --include-superseded --trace T.A --after-miss T.B
# Lines: path=... title=... kind=... heat=... snippet=...
mmfs_recall() { mmfs_recall_ranked 0 "$@"; }

mmfs_log_recall() {
  local trace="$1" ranked="$2" path paths=""
  shift 2
  set -- "qv=1" "key=$qkey" "parent=${parent:--}" "$@"
  if [ -n "$trace" ]; then
    while IFS=$'\t' read -r _ _ _ _ path _; do
      [ -n "$path" ] || continue
      paths="${paths}${paths:+,}$(printf '%s' "$path" | mm_obs_hex)"
    done <<< "$ranked"
    set -- "trace_v=1" "trace=$trace" "paths=$paths" "$@"
  fi
  mm_obs_log event=recall "$@"
}

# Evaluation uses the same ranking with structured output and no vault writes.
mmfs_recall_ranked() {
  local eval_output="$1"
  shift
  local q="" limit=5 use_graph=1 include_superseded=0 trace="" parent="" qkey=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --limit)
        [ $# -ge 2 ] || mm_die "recall: --limit requires a value"
        limit="$2"
        shift 2
        ;;
      --trace|--after-miss) mm_set_id "$1" "${2:-}"; shift 2 ;;
      --no-graph) use_graph=0; shift ;;
      --include-superseded) include_superseded=1; shift ;;
      --*) mm_die "recall: unknown flag $1" ;;
      *)
        if [ -n "$q" ]; then
          q="$q $1"
        else
          q="$1"
        fi
        shift
        ;;
    esac
  done
  mm_check_origin recall
  [ -n "$q" ] || mm_die "usage: recall <query> [--limit N] [--no-graph] [--include-superseded] [--trace T.A]"
  [ "$eval_output" = 1 ] || mmfs_ensure_vault
  [ -d "$MM_VAULT/brain" ] || return 0

  local abs rel fpath snippet
  local title kind heat updated hs ks
  local q_tok rank_a=0 token_n=0 tok tok_hits
  local tmpa tmpb tmpm tok_file union_file scored_file
  q_tok="$(printf '%s' "$q" | tr ' ' '_')"
  tmpa="$(mktemp)"
  tmpb="$(mktemp)"
  tmpm="$(mktemp)"
  tok_file="$(mktemp)"
  union_file="$(mktemp)"
  scored_file="$(mktemp)"
  mmfs_query_tokens "$q" > "$tok_file"
  if [ "$eval_output" != 1 ]; then
    qkey="$(awk '{printf "%s%s", (NR>1 ? " " : ""), $0}' "$tok_file" | mm_obs_hex)"
  fi
  token_n="$(grep -c . "$tok_file" 2>/dev/null || true)"
  [ -n "$token_n" ] || token_n=0

  if [ "$token_n" -gt 0 ]; then
    while IFS= read -r tok || [ -n "$tok" ]; do
      [ -n "$tok" ] || continue
      if command -v rg >/dev/null 2>&1; then
        rg -l -F -- "$tok" "$MM_VAULT/brain" 2>/dev/null || true
      else
        grep -rlF -- "$tok" "$MM_VAULT/brain" 2>/dev/null || true
      fi
    done < "$tok_file" | sort -u > "$union_file"
  fi

  if [ -s "$union_file" ]; then
    while IFS= read -r abs || [ -n "$abs" ]; do
      [ -f "$abs" ] || continue
      fpath="${abs#"$MM_VAULT"/}"
      mmfs_search_file_ok "$abs" "" "" "" 0 "$include_superseded" || continue
      mmfs_is_moc "$abs" && continue
      tok_hits=0
      snippet=""
      while IFS= read -r tok || [ -n "$tok" ]; do
        [ -n "$tok" ] || continue
        if command -v rg >/dev/null 2>&1; then
          if rg -F -q -- "$tok" "$abs" 2>/dev/null; then
            tok_hits=$((tok_hits + 1))
            if [ -z "$snippet" ]; then
              snippet="$(rg --no-heading -n -F -m 1 -- "$tok" "$abs" 2>/dev/null | head -1)"
            fi
          fi
        else
          if grep -Fq -- "$tok" "$abs" 2>/dev/null; then
            tok_hits=$((tok_hits + 1))
            if [ -z "$snippet" ]; then
              snippet="$(grep -nF -- "$tok" "$abs" 2>/dev/null | head -1)"
            fi
          fi
        fi
      done < "$tok_file"
      [ "$tok_hits" -gt 0 ] || continue
      snippet="$(printf '%s' "$snippet" | sed -E 's/^[0-9]+://; s/^[^:]+:[0-9]+://' | tr '\n\r\t' ' ' | sed -E 's/  +/ /g; s/^ //; s/ $//' | cut -c1-120)"
      title="$(mmfs_get_prop "$abs" title)"
      [ -n "$title" ] || title="$(basename "$fpath" .md)"
      kind="$(mmfs_get_prop "$abs" kind)"
      [ -n "$kind" ] || kind="-"
      heat="$(mmfs_get_prop "$abs" heat)"
      [ -n "$heat" ] || heat="seedling"
      updated="$(mmfs_get_prop "$abs" updated)"
      [ -n "$updated" ] || updated="1970-01-01"
      hs="$(mmfs_heat_score "$heat")"
      ks="$(mmfs_kind_score "$kind")"
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$tok_hits" "$fpath" "$hs" "$ks" "$updated" "$title" "$kind" "$heat" "$snippet" >> "$scored_file"
    done < "$union_file"
  fi

  if [ -s "$scored_file" ]; then
    sort -t '	' -k1,1nr -k5,5r "$scored_file" | while IFS='	' read -r _th fpath hs ks updated title kind heat snippet; do
      [ -n "$fpath" ] || continue
      rank_a=$((rank_a + 1))
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$fpath" "$rank_a" "$hs" "$ks" "$updated" "$title" "$kind" "$heat" "$snippet"
    done > "$tmpa"
  fi
  rm -f "$tok_file" "$union_file" "$scored_file"

  local seen=""
  if [ -s "$tmpa" ]; then
    while IFS='	' read -r fpath _r _hs _ks _u _t _k _h _s; do
      [ -n "$fpath" ] || continue
      seen="${seen}|$fpath|"
    done < "$tmpa"
  fi
  if [ ! -s "$tmpa" ]; then
    [ "$eval_output" = 1 ] || mmfs_log_recall "$trace" "" "q=$q_tok" "token_n=$token_n" "hits=0" "top="
    rm -f "$tmpa" "$tmpb" "$tmpm"
    return 0
  fi

  # Graph expansion: one-hop neighbors of top min(5,|A|) FTS hits
  if [ "$use_graph" = 1 ]; then
    local topn=0 max_seed=5 nbr_count=0 max_nbr=50
    local seed_path seed_title nt nrel nabs nfile
    while IFS='	' read -r seed_path _r _hs _ks _u seed_title _k _h _s; do
      [ -n "$seed_path" ] || continue
      topn=$((topn + 1))
      [ "$topn" -gt "$max_seed" ] && break
      nfile="$MM_VAULT/$seed_path"
      # outgoing
      while IFS= read -r nt; do
        [ -n "$nt" ] || continue
        nrel="$(mmfs_title_to_relpath "$nt")"
        [ -n "$nrel" ] || continue
        nabs="$MM_VAULT/$nrel"
        mmfs_search_file_ok "$nabs" "" "" "" 0 "$include_superseded" || continue
        mmfs_is_moc "$nabs" && continue
        case "$seen" in *"|$nrel|"*) continue ;; esac
        seen="${seen}|$nrel|"
        nbr_count=$((nbr_count + 1))
        [ "$nbr_count" -gt "$max_nbr" ] && break 2
        title="$(mmfs_get_prop "$nabs" title)"
        [ -n "$title" ] || title="$(basename "$nrel" .md)"
        kind="$(mmfs_get_prop "$nabs" kind)"
        [ -n "$kind" ] || kind="-"
        heat="$(mmfs_get_prop "$nabs" heat)"
        [ -n "$heat" ] || heat="seedling"
        updated="$(mmfs_get_prop "$nabs" updated)"
        [ -n "$updated" ] || updated="1970-01-01"
        hs="$(mmfs_heat_score "$heat")"
        ks="$(mmfs_kind_score "$kind")"
        snippet="graph-neighbor of $seed_title"
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
          "$nrel" "$nbr_count" "$hs" "$ks" "$updated" "$title" "$kind" "$heat" "$snippet" >> "$tmpb"
      done <<EOF
$(mmfs_wikilink_targets "$nfile")
EOF
      # incoming (backlinks)
      while IFS= read -r nrel; do
        [ -n "$nrel" ] || continue
        case "$nrel" in
          /*) nabs="$nrel"; nrel="${nabs#"$MM_VAULT"/}" ;;
          *) nabs="$MM_VAULT/$nrel" ;;
        esac
        [ -f "$nabs" ] || continue
        mmfs_search_file_ok "$nabs" "" "" "" 0 "$include_superseded" || continue
        mmfs_is_moc "$nabs" && continue
        case "$seen" in *"|$nrel|"*) continue ;; esac
        seen="${seen}|$nrel|"
        nbr_count=$((nbr_count + 1))
        [ "$nbr_count" -gt "$max_nbr" ] && break 2
        title="$(mmfs_get_prop "$nabs" title)"
        [ -n "$title" ] || title="$(basename "$nrel" .md)"
        kind="$(mmfs_get_prop "$nabs" kind)"
        [ -n "$kind" ] || kind="-"
        heat="$(mmfs_get_prop "$nabs" heat)"
        [ -n "$heat" ] || heat="seedling"
        updated="$(mmfs_get_prop "$nabs" updated)"
        [ -n "$updated" ] || updated="1970-01-01"
        hs="$(mmfs_heat_score "$heat")"
        ks="$(mmfs_kind_score "$kind")"
        snippet="graph-backlink to $seed_title"
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
          "$nrel" "$nbr_count" "$hs" "$ks" "$updated" "$title" "$kind" "$heat" "$snippet" >> "$tmpb"
      done <<EOF
$(mmfs_backlinks "$seed_title" 2>/dev/null || true)
EOF
    done < "$tmpa"
  fi

  # RRF merge: score = 1/(60+ra) + 1/(60+rb); missing rank=1000
  awk -F'	' -v k=60 '
    FNR==NR {
      # list A: path ra hs ks updated title kind heat snippet
      path=$1; ra=$2
      meta[path]=$3 "\t" $4 "\t" $5 "\t" $6 "\t" $7 "\t" $8 "\t" $9
      rankA[path]=ra
      next
    }
    {
      path=$1; rb=$2
      if (!(path in meta)) {
        meta[path]=$3 "\t" $4 "\t" $5 "\t" $6 "\t" $7 "\t" $8 "\t" $9
      }
      rankB[path]=rb
    }
    END {
      for (p in meta) {
        ra = (p in rankA) ? rankA[p] : 1000
        rb = (p in rankB) ? rankB[p] : 1000
        score = 1.0/(k+ra) + 1.0/(k+rb)
        split(meta[p], m, "\t")
        # score hs ks updated path title kind heat snippet
        printf "%.8f\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", score, m[1], m[2], m[3], p, m[4], m[5], m[6], m[7]
      }
    }
  ' "$tmpa" "$tmpb" 2>/dev/null | sort -t'	' -k1,1nr -k2,2nr -k3,3nr -k4,4r > "$tmpm"

  local ranked hits=0 titles top_tok
  ranked="$(head -n "$limit" "$tmpm")"
  if [ "$eval_output" = 1 ]; then
    printf '%s\n' "$ranked" | awk -F '\t' 'NF { print $5 "\t" $6 }'
    rm -f "$tmpa" "$tmpb" "$tmpm"
    return 0
  fi
  hits="$(printf '%s\n' "$ranked" | grep -c . || true)"
  titles="$(printf '%s\n' "$ranked" | awk -F'	' '{ printf "%s%s", (NR>1?",":""), $6 }')"
  top_tok="$(printf '%s' "$titles" | tr ' ' '_')"
  mmfs_log_recall "$trace" "$ranked" "q=$q_tok" "token_n=$token_n" "hits=$hits" "top=$top_tok"
  printf '%s\n' "$ranked" | while IFS='	' read -r _sc _hs _ks _upd fpath title kind heat snippet; do
    [ -n "$fpath" ] || continue
    if [ "$MM_JSON" = 1 ]; then
      printf '%s' "$snippet" | mmfs_json recall "$fpath" "$title" "$kind" "$heat" || exit 1
    else
      printf 'path=%s title=%s kind=%s heat=%s snippet=%s\n' "$fpath" "$title" "$kind" "$heat" "$snippet"
    fi
  done
  local emit_rc=$?
  rm -f "$tmpa" "$tmpb" "$tmpm"
  return "$emit_rc"
}

# All tags with counts (expects inline "tags: [a, b]" frontmatter).
mmfs_tags() {
  [ -d "$MM_VAULT/brain" ] || return 0
  grep -rh '^tags:' "$MM_VAULT/brain" 2>/dev/null \
    | sed -E 's/^tags:[[:space:]]*//; s/^\[//; s/\][[:space:]]*$//' \
    | tr ',' '\n' \
    | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' \
    | grep -v '^$' \
    | sort | uniq -c | sort -rn
}

# Search tools return absolute paths. Remove only a literal root prefix:
# regex and replacement metacharacters in the configured path are data.
mmfs_relative_hits() {
  local skip="${1:-}" hit
  while IFS= read -r hit; do
    [ "$hit" != "$skip" ] || continue
    case "$hit" in
      "$MM_VAULT"/*) printf '%s\n' "${hit#"$MM_VAULT"/}" ;;
    esac
  done
}

mmfs_tag() {
  local tag="$1"
  [ -n "$tag" ] || mm_die "usage: tag <name>"
  [ -d "$MM_VAULT/brain" ] || return 0
  grep -rl -- "^tags:.*$tag" "$MM_VAULT/brain" 2>/dev/null \
    | mmfs_relative_hits
}

# Backlinks: files referencing [[Title. Approximate (aliases not resolved).
mmfs_backlinks() {
  local ref="$1"
  local file; file="$(mmfs_locate "$ref")" || return 1
  local title; title="$(mmfs_get_prop "$file" title 2>/dev/null)"
  [ -n "$title" ] || title="$(mmfs_sanitize_title "$ref")"
  local key="[[$title"
  if command -v rg >/dev/null 2>&1; then
    rg -l -F "$key" "$MM_VAULT" 2>/dev/null
  else
    grep -rl -F "$key" "$MM_VAULT" 2>/dev/null
  fi | mmfs_relative_hits "$file"
}

# Outgoing wikilinks from a note.
mmfs_links() {
  local ref="$1"
  local file; file="$(mmfs_locate "$ref")"
  [ -n "$file" ] || mm_die "note not found: $ref"
  grep -oE '\[\[[^]]+\]\]' "$file" 2>/dev/null \
    | sed -E 's/^\[\[//; s/\]\]$//; s/\|.*$//' \
    | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' \
    | sort -u
}

# Emit graph edges: "LINK<TAB>src_rel<TAB>target_text"
# Scans brain/ and daily/ so distill pointers from daily notes count.
mmfs_graph() {
  local f
  {
    [ -d "$MM_VAULT/brain" ] && find "$MM_VAULT/brain" -type f -name '*.md' 2>/dev/null
    [ -d "$MM_VAULT/daily" ] && find "$MM_VAULT/daily" -type f -name '*.md' 2>/dev/null
  } | while read -r f; do
    [ -n "$f" ] || continue
    local rel="${f#"$MM_VAULT"/}"
    awk -v src="$rel" '
      {
        s = $0
        while (match(s, /\[\[[^]]+\]\]/)) {
          tgt = substr(s, RSTART+2, RLENGTH-4)
          sub(/\|.*/, "", tgt)
          gsub(/^[ \t]+|[ \t]+$/, "", tgt)
          printf "LINK\t%s\t%s\n", src, tgt
          s = substr(s, RSTART+RLENGTH)
        }
      }
    ' "$f"
  done
}

mmfs_orphans() {
  local tmp; tmp="$(mktemp)"
  mmfs_graph > "$tmp" 2>/dev/null
  local f stem rel
  find "$MM_VAULT/brain" -type f -name '*.md' 2>/dev/null | while read -r f; do
    stem="$(basename "$f" .md)"
    rel="${f#"$MM_VAULT"/}"
    if awk -F'\t' -v t="$stem" '$3 == t { f = 1 } END { exit !f }' "$tmp"; then
      :
    else
      printf '%s\n' "$rel"
    fi
  done
  rm -f "$tmp"
}

# Return 0 if target text resolves to an existing vault note (brain, daily, or path).
mmfs_target_exists() {
  local target="$1"
  [ -n "$target" ] || return 1
  if find "$MM_VAULT/brain" -type f -name "$target.md" 2>/dev/null | grep -q .; then
    return 0
  fi
  mm_path_syntax "$target" || return 1
  mm_path_resolve "$MM_VAULT/$target" >/dev/null || return 1
  mm_path_resolve "$MM_VAULT/$target.md" >/dev/null || return 1
  if [ -f "$MM_VAULT/daily/$target.md" ]; then
    return 0
  fi
  if [ -f "$MM_VAULT/$target" ] || [ -f "$MM_VAULT/$target.md" ]; then
    return 0
  fi
  return 1
}

mmfs_unresolved() {
  local tmp; tmp="$(mktemp)"
  mmfs_graph > "$tmp" 2>/dev/null
  cut -f3 "$tmp" 2>/dev/null | sort -u | while read -r target; do
    [ -n "$target" ] || continue
    if ! mmfs_target_exists "$target"; then
      printf '%s\n' "$target"
    fi
  done
  rm -f "$tmp"
}

mmfs_move() {
  local ref="$1" to="$2" file dest parent
  file="$(mmfs_locate "$ref")"
  [ -n "$file" ] || mm_die "note not found: $ref"
  [ -n "$to" ] || mm_die "missing destination"
  case "$to" in /*) dest="$to" ;; *) dest="$MM_VAULT/$to" ;; esac
  if [[ "$to" == */ ]] || [ -d "$dest" ]; then
    dest="${dest%/}/${file##*/}"
  fi
  mm_path_require "$dest"
  [ ! -e "$dest" ] || mm_die "destination already exists"
  parent="${dest%/*}"
  mkdir -p "$parent" || mm_die "cannot create destination"
  mv "$file" "$dest" || mm_die "move failed"
  mm_log "moved: ${file#"$MM_VAULT"/} -> ${dest#"$MM_VAULT"/}"
}

mmfs_rename() {
  local ref="$1" newname="$2"
  local file; file="$(mmfs_locate "$ref")"
  [ -n "$file" ] || mm_die "note not found: $ref"
  local clean; clean="$(mmfs_sanitize_title "$newname")"
  mm_path_syntax "$newname" && mm_path_component "$clean" || mm_die "invalid title"
  local dest; dest="$(dirname "$file")/$clean.md"
  mm_path_require "$dest"
  [ "$file" = "$dest" ] && { mm_log "name unchanged"; return 0; }
  # Capture old wikilink keys (stem, title, aliases) before the file moves.
  local old_keys; old_keys="$(mm_wikilink_keys_for_file "$file")"
  [ ! -e "$dest" ] || mm_die "destination already exists"
  mv "$file" "$dest" || mm_die "rename failed"
  # Update the destination's frontmatter title to the new sanitized title.
  mmfs_set_prop "$dest" title "$clean"
  # Rewrite [[Old]] / [[Old|label]] across brain/ and daily/.
  local files_updated=0
  if [ -n "$old_keys" ]; then
    local rewrite_out rewrite_rc
    rewrite_out="$(printf '%s\n' "$old_keys" | mm_rewrite_wikilinks "$clean")"
    rewrite_rc=$?
    if [ "$rewrite_rc" -ne 0 ]; then
      mm_die "rename: wikilink rewrite failed (note already renamed to ${dest#"$MM_VAULT"/})"
    fi
    files_updated="${rewrite_out#files_updated=}"
  fi
  mm_log "renamed: ${file#"$MM_VAULT"/} -> ${dest#"$MM_VAULT"/} (wikilinks updated: ${files_updated} files)"
}
