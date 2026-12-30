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

# Bare names must be unique. Never use a partial inventory on failure.
mmfs_find_note() {
  local title="$1" hit
  mm_path_component "$title" || return 1
  hit="$(mm_relations "$title")" || return 1
  [ -n "$hit" ] || return 0
  mm_path_resolve "$hit"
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

# Quote YAML indicators, implicit numbers and other non-plain titles.
mmfs_yaml_title() {
  local t="$1" lower tick="'"
  lower="$(printf '%s' "$t" | LC_ALL=C tr 'A-Z' 'a-z')"
  case "$lower" in
    true|false|yes|no|on|off|null|y|n|[0-9]*|[.+-]*|*' #'*|*': '*|*:|\
    '['*|']'*|'{'*|'}'*|','*|'?'*|'#'*|'&'*|'*'*|'!'*|'|'*|'>'*|\
    "'"*|'"'*|'%'*|'@'*|'`'*|'~')
      printf "'%s'" "${t//$tick/$tick$tick}" ;;
    *) printf '%s' "$t" ;;
  esac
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
    printf 'title: %s\n' "$(mmfs_yaml_title "$title_clean")"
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
  mm_obs_access read "$file" "$t" "$k" "${2:-}"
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
    NR==1 { if ($0 !~ /^---[ \t]*\r?$/) exit; next }
    /^---[ \t]*\r?$/ { if (found) print value; exit }
    !found && $0 ~ "^"n":" {
      sub("^"n":[[:space:]]*", "")
      sub(/[ \t\r]+$/, "")
      q=substr($0,1,1)
      if (length($0)>1 && (q=="\"" || q=="\047") && substr($0,length($0))==q) {
        $0=substr($0,2,length($0)-2)
        if (q=="\047") gsub(/\047\047/,"\047")
      }
      value=$0; found=1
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
# Flags: --limit N --no-graph --paired --include-superseded --trace T.A --after-miss T.B --agent NAME
# Lines: path=... title=... kind=... heat=... snippet=...
mmfs_recall() { mmfs_recall_ranked 0 "$@"; }

mmfs_log_recall() {
  local trace="$1" ranked="$2" path paths="" version origins="-"
  shift 2
  version="$(mm_version 2>/dev/null)" || version=unknown
  # Only graph-exclusive paths enter list B. Join its direction column
  # after truncation so neither sort keys nor displayed fields change.
  if [ -n "$ranked" ]; then
    origins="$(awk -F '\t' '
      FILENAME != "-" { if ($NF ~ /^[oi]$/) direction[$1]=$NF; next }
      NF { printf "%s", ($5 in direction ? direction[$5] : "f") }
    ' "$tmpb" - <<< "$ranked")" || origins="-"
  fi
  local obs="1:$agent:$version:$use_graph:$origins"
  if [ "$paired" = 1 ]; then
    obs="2:$agent:$version:1:$origins:p1:$limit:$off_hits:$format:$on_bytes:$off_bytes:$vector"
  fi
  set -- "qv=1" "key=$qkey" "parent=${parent:--}" "obs=$obs" "$@"
  if [ -n "$trace" ]; then
    while IFS=$'\t' read -r _ _ _ _ path _; do
      [ -n "$path" ] || continue
      paths="${paths}${paths:+,}$(printf '%s' "$path" | mm_obs_hex)"
    done <<< "$ranked"
    set -- "trace_v=1" "trace=$trace" "paths=$paths" "$@"
  fi
  mm_obs_log event=recall "$@"
}

# A backend failure must not turn into an apparent evaluation miss.
mmfs_rank_cleanup() {
  rm -f "$tmpa" "$tmpb" "$tmpm" "$tok_file" "$union_file" "$scored_file"
}

# The sorted full-text hits are the only candidates for protection. Compare
# literal tokens (including punctuation) without constructing a query regex.
mmfs_protect_hits() {
  LC_ALL=C MV_QUERY="$q" MV_ROOT="$MM_VAULT" awk -F '\t' '
    function independent(file,   line,found,at,start,left,right,rc) {
      while ((rc=getline line < file)>0) {
        start=1
        while ((at=index(substr(line,start),token))) {
          at+=start-1
          left=(at==1 ? "" : substr(line,at-1,1))
          right=substr(line,at+length(token),1)
          if (left !~ /[a-zA-Z0-9_.:+-]/ && right !~ /[a-zA-Z0-9_.:+-]/) {
            found=1; break
          }
          start=at+1
        }
        if (found) break
      }
      close(file)
      if (rc<0) exit 1
      return found
    }
    function emit(i,protected) {
      print path[i] "\t" ++rank "\t" meta[i] "\t" protected
      printed[i]=1
    }
    FILENAME==ARGV[1] {
      if (!seen["t:" $0]++) distinct++
      token=$0; total++; next
    }
    {
      path[++n]=$2
      meta[n]=$3 "\t" $4 "\t" $5 "\t" $6 "\t" $7 "\t" $8 "\t" $9
      stem=$2; sub(/^.*\//,"",stem); sub(/\.md$/,"",stem)
      q="q:" ENVIRON["MV_QUERY"]
      if (q=="q:" $6 || q=="q:" stem) exact[++e]=n
      else if ((distinct>1 && $1==total) ||
               (distinct==1 && token ~ /[0-9_.:+-]/ && token ~ /[a-zA-Z0-9]/ &&
                independent(ENVIRON["MV_ROOT"] "/" $2))) strong[++s]=n
    }
    END {
      for (i=1;i<=e && rank<3;i++) emit(exact[i],1)
      for (i=1;i<=s && rank<3;i++) emit(strong[i],1)
      if (n && !rank) emit(1,1)
      for (i=1;i<=n;i++) if (!printed[i]) emit(i,0)
    }
  ' "$tok_file" -
}

# One pass over resolved edges. Count each supporting seed once, including
# mutual links. Keep the best seed and the first actual outgoing witness.
mmfs_graph_pool() {
  LC_ALL=C awk -F '\t' '
    function add(seed,p,out,offset,    r) {
      if (!(seed in seeds) || p in direct) return
      r=seeds[seed]
      if (!seen[r,p]++) support[p]++
      if (!best[p] || r<best[p]) best[p]=r
      if (out && (!source[p] || r<source[p] || (r==source[p] && offset<pos[p]))) {
        source[p]=r; pos[p]=offset
      }
    }
    FILENAME==ARGV[1] {
      direct[$1]=1
      if (FNR<=5) {seeds[$1]=FNR; title[FNR]=$6}
      next
    }
    $9=="resolved" && $2!=$10 {add($2,$10,1,$4+0); add($10,$2,0,0)}
    END {
      OFS="\t"
      for (p in support) {
        r=(source[p] ? source[p] : best[p])
        print support[p],best[p],(source[p] ? "o" : "i"),r,pos[p]+0,p,title[r]
      }
    }
  ' "$tmpa" "$MM_REL_DIR/rows" |
    LC_ALL=C sort -t $'\t' -k1,1nr -k2,2n -k3,3r -k4,4n -k5,5n -k6,6 |
    while IFS=$'\t' read -r count best dir witness offset path seed; do
      [ -f "$MM_VAULT/$path" ] || continue
      mmfs_search_file_ok "$MM_VAULT/$path" "" "" "" 0 "$include_superseded" || continue
      mmfs_is_moc "$MM_VAULT/$path" && continue
      printf '%s\t%s\t%s\t%s\n' "$best" "$dir" "$path" "$seed"
    done |
    # Admit one eligible path per seed and direction per round. Restore
    # support order after admission so fairness does not become a rank bonus.
    awk -F '\t' '{print ++round[$1,$2] "\t" NR "\t" $2 "\t" $3 "\t" $4}' |
    sort -k1,1n -k2,2n | awk 'NR<=50' | sort -k2,2n
}

# Fill a shortfall only in the last replaceable graph slots of the first
# five. Keep all full-text positions and return displaced paths in the tail.
mmfs_balance_graph() {
  local reverse_slots=1
  awk -F '\t' -v quota="$reverse_slots" '
    FILENAME==ARGV[1] {direction[$1]=$10; next}
    {
      line[++n]=$0
      d=direction[$5]
      if (n<=5 && d=="o") slots[++available]=n
      if (n<=5 && d=="i") quota--
      if (n>5 && d=="i" && found<quota) tail[++found]=n
    }
    END {
      count=(found<available ? found : available)
      for (i=1;i<=count;i++) {
        a=slots[available-count+i]; b=tail[i]
        tmp=line[a]; line[a]=line[b]; line[b]=tmp
      }
      for (i=1;i<=n;i++) print line[i]
    }
  ' "$tmpb" -
}

# The real graph-off comparator runs on raw scores, before any protection.
mmfs_rank_off() {
  local rank_a=0
  sort -t '	' -k1,1nr -k5,5r "$scored_file" | while IFS='	' read -r _th fpath hs ks updated title kind heat snippet; do
    [ -n "$fpath" ] || continue
    rank_a=$((rank_a + 1))
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$fpath" "$rank_a" "$hs" "$ks" "$updated" "$title" "$kind" "$heat" "$snippet"
  done > "$tmpa"
}

# RRF merge: score = 1/(60+ra) + 1/(60+rb); missing rank=1000
mmfs_merge_ranks() {
  awk -F'	' -v k=60 '
    FNR==NR {
      # list A: path ra hs ks updated title kind heat snippet
      path=$1; ra=$2
      meta[path]=$3 "\t" $4 "\t" $5 "\t" $6 "\t" $7 "\t" $8 "\t" $9
      rankA[path]=ra
      if ($10==1) protected[path]=1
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
        if (p in protected) score=4-ra
        split(meta[p], m, "\t")
        # score hs ks updated path title kind heat snippet
        printf "%.8f\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", score, m[1], m[2], m[3], p, m[4], m[5], m[6], m[7]
      }
    }
  ' "$tmpa" "$tmpb" 2>/dev/null | sort -t'	' -k1,1nr -k2,2nr -k3,3nr -k4,4r > "$tmpm"
}

mmfs_emit_recall() {
  if [ "$MM_EXPLAIN" = 1 ]; then
    mm_explain recall "" "$tmpa" "$tmpb"
    return $?
  fi
  while IFS='	' read -r _sc _hs _ks _upd fpath title kind heat snippet; do
    [ -n "$fpath" ] || continue
    if [ "$MM_JSON" = 1 ]; then
      printf '%s' "$snippet" | mmfs_json recall "$fpath" "$title" "$kind" "$heat" || exit 1
    else
      printf 'path=%s title=%s kind=%s heat=%s snippet=%s\n' "$fpath" "$title" "$kind" "$heat" "$snippet"
    fi
  done
}

# No second retrieval, graph view or ledger event. List B is still empty.
mmfs_off_reference() {
  local off_ranked
  mmfs_rank_off && mmfs_merge_ranks || return 1
  off_ranked="$(head -n "$limit" "$tmpm")" || return 1
  [ -n "$off_ranked" ] || return 1
  cut -f5 <<< "$off_ranked" > "$MM_REL_DIR/display" || return 1
  off_hits="$(awk 'END {print NR}' "$MM_REL_DIR/display")" || return 1
  off_bytes="$(MM_REL_DIR="" mmfs_emit_recall <<< "$off_ranked" | wc -c | tr -d '[:space:]')"
}

# Evaluation uses the same ranking with structured output and no vault writes.
mmfs_recall_ranked() {
  local eval_output="$1"
  shift
  local paired=0 limits=0 strict="$eval_output" format=t off_hits=0 on_bytes=0 off_bytes=0 vector="-"
  local q="" limit=5 use_graph=1 include_superseded=0 trace="" parent="" qkey="" agent=unknown
  while [ $# -gt 0 ]; do
    case "$1" in
      --limit)
        case "${2:-}" in ''|--*) mm_die "recall: --limit requires a value" ;; esac
        limits=$((limits + 1))
        limit="$2"
        shift 2
        ;;
      --trace|--after-miss) mm_set_id "$1" "${2:-}"; shift 2 ;;
      --agent)
        [ "$agent" = unknown ] || mm_die "recall: duplicate --agent"
        # Keep in sync with mm_target_list in install/targets.sh.
        case "${2:-}" in
          claude|pi|codex|opencode|crush|gemini|cline|cursor|trae|copilot) agent="$2" ;;
          *) mm_die "recall: --agent requires a supported caller" ;;
        esac
        shift 2
        ;;
      --explain)
        [ "$MM_JSON" = 1 ] && [ "$MM_EXPLAIN" = 0 ] || mm_die "recall: use --json --explain once"
        MM_EXPLAIN=1; shift ;;
      --paired)
        [ "$paired" = 0 ] || mm_die "recall: duplicate --paired"
        paired=1; shift ;;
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
  if [ "$paired" = 1 ]; then
    [ -n "$trace" ] && [ "$use_graph" = 1 ] || mm_die "recall: --paired requires --trace and graph expansion"
    [ "$limits" -le 1 ] && [[ "$limit" =~ ^[1-9][0-9]{0,5}$ ]] ||
      mm_die "recall: --paired accepts one --limit from 1 to 999999"
    strict=1
    [ "$MM_JSON" = 0 ] || format=j
    [ "$MM_EXPLAIN" = 0 ] || format=e
  fi
  [ -n "$q" ] || mm_die "usage: recall <query> [--limit N] [--no-graph | --paired] [--include-superseded] [--trace T.A] [--agent NAME]"
  [ "$eval_output" = 1 ] || mmfs_ensure_vault
  if [ "$paired" = 1 ]; then
    MM_EXPLAIN=1 mm_rel_prepare
  elif [ "$use_graph" = 1 ]; then
    mm_rel_prepare
  fi
  [ -d "$MM_VAULT/brain" ] || return 0

  local abs rel fpath snippet
  local title kind heat updated hs ks
  local q_tok token_n=0 tok tok_hits
  local tmpa tmpb tmpm tok_file union_file scored_file
  q_tok="$(printf '%s' "$q" | tr ' \t\r\n' '_')"
  tmpa="$(mktemp)"
  tmpb="$(mktemp)"
  tmpm="$(mktemp)"
  tok_file="$(mktemp)"
  union_file="$(mktemp)"
  scored_file="$(mktemp)"
  if [ "$strict" = 1 ]; then
    [ -f "$tmpa" ] && [ -f "$tmpb" ] && [ -f "$tmpm" ] && [ -f "$tok_file" ] &&
      [ -f "$union_file" ] && [ -f "$scored_file" ] || { mmfs_rank_cleanup; return 1; }
  fi
  mmfs_query_tokens "$q" > "$tok_file" || { mmfs_rank_cleanup; return 1; }
  if [ "$eval_output" != 1 ]; then
    qkey="$(awk '{printf "%s%s", (NR>1 ? " " : ""), $0}' "$tok_file" | mm_obs_hex)"
  fi
  token_n="$(grep -c . "$tok_file" 2>/dev/null)" || [ "$?" = 1 ] || { mmfs_rank_cleanup; return 1; }
  [ -n "$token_n" ] || token_n=0

  if [ "$token_n" -gt 0 ]; then
    while IFS= read -r tok || [ -n "$tok" ]; do
      [ -n "$tok" ] || continue
      if command -v rg >/dev/null 2>&1; then
        rg -l -F -- "$tok" "$MM_VAULT/brain" 2>/dev/null || [ "$?" = 1 ] || [ "$strict" != 1 ] || exit 1
      else
        grep -rlF -- "$tok" "$MM_VAULT/brain" 2>/dev/null || [ "$?" = 1 ] || [ "$strict" != 1 ] || exit 1
      fi
    done < "$tok_file" | sort -u > "$union_file" || { mmfs_rank_cleanup; return 1; }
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
              snippet="$(rg --no-heading -n -F -m 1 -- "$tok" "$abs" 2>/dev/null)" || [ "$strict" != 1 ] || { mmfs_rank_cleanup; return 1; }
            fi
          elif [ "$?" -gt 1 ] && [ "$strict" = 1 ]; then
            mmfs_rank_cleanup; return 1
          fi
        else
          if grep -Fq -- "$tok" "$abs" 2>/dev/null; then
            tok_hits=$((tok_hits + 1))
            if [ -z "$snippet" ]; then
              snippet="$(grep -nF -m 1 -- "$tok" "$abs" 2>/dev/null)" || [ "$strict" != 1 ] || { mmfs_rank_cleanup; return 1; }
            fi
          elif [ "$?" -gt 1 ] && [ "$strict" = 1 ]; then
            mmfs_rank_cleanup; return 1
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

  if [ "$paired" = 1 ] && [ -s "$scored_file" ]; then
    mmfs_off_reference || { mmfs_rank_cleanup; return 1; }
  fi
  if [ "$use_graph" = 1 ] && [ -s "$scored_file" ]; then
    LC_ALL=C sort -t $'\t' -k1,1nr -k5,5r "$scored_file" | mmfs_protect_hits > "$tmpa" ||
      { mmfs_rank_cleanup; return 1; }
  elif [ -s "$scored_file" ]; then
    mmfs_rank_off || { mmfs_rank_cleanup; return 1; }
  fi
  if [ ! -s "$tmpa" ]; then
    [ "$eval_output" = 1 ] || mmfs_log_recall "$trace" "" "q=$q_tok" "token_n=$token_n" "hits=0" "top="
    mmfs_rank_cleanup
    return 0
  fi

  if [ "$use_graph" = 1 ]; then
    local nbr_count=0 nrel nabs seed_title direction
    mmfs_graph_pool > "$union_file" || { mmfs_rank_cleanup; return 1; }
    while IFS=$'\t' read -r _round _order direction nrel seed_title; do
      nabs="$MM_VAULT/$nrel"
      nbr_count=$((nbr_count + 1))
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
      [ "$direction" = o ] || snippet="graph-backlink to $seed_title"
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$nrel" "$nbr_count" "$hs" "$ks" "$updated" "$title" "$kind" "$heat" "$snippet" "$direction" >> "$tmpb"
    done < "$union_file"
  fi

  mmfs_merge_ranks || { mmfs_rank_cleanup; return 1; }

  local ranked hits=0 titles top_tok
  local ordered="$tmpm"
  if [ -s "$tmpb" ]; then
    ordered="$scored_file"
    mmfs_balance_graph < "$tmpm" > "$ordered" || { mmfs_rank_cleanup; return 1; }
  fi
  ranked="$(head -n "$limit" "$ordered")" || { mmfs_rank_cleanup; return 1; }
  if [ "$eval_output" = 1 ]; then
    printf '%s\n' "$ranked" | awk -F '\t' 'NF { print $5 "\t" $6 }' || { mmfs_rank_cleanup; return 1; }
    mmfs_rank_cleanup
    return 0
  fi
  hits="$(printf '%s\n' "$ranked" | grep -c . || true)"
  titles="$(printf '%s\n' "$ranked" | awk -F'	' '{ printf "%s%s", (NR>1?",":""), $6 }')"
  top_tok="$(printf '%s' "$titles" | tr ' \t\r\n' '_')"
  local rendered
  if [ "$paired" = 1 ]; then
    vector="$(mm_explain recall "" "$tmpa" "$tmpb" "$MM_REL_DIR/display" <<< "$ranked")" &&
      rendered="$(mmfs_emit_recall <<< "$ranked")" &&
      on_bytes="$(printf '%s\n' "$rendered" | wc -c | tr -d '[:space:]')" ||
      { mmfs_rank_cleanup; return 1; }
  fi
  mmfs_log_recall "$trace" "$ranked" "q=$q_tok" "token_n=$token_n" "hits=$hits" "top=$top_tok"
  if [ "$paired" = 1 ]; then
    printf '%s\n' "$rendered"
  else
    printf '%s\n' "$ranked" | mmfs_emit_recall
  fi
  local emit_rc=$?
  mmfs_rank_cleanup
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

mmfs_note_edges() {
  local file
  file="$(mmfs_locate "$2")" && [ -f "$file" ] || mm_die "note not found: $2"
  if [ "$MM_EXPLAIN" = 1 ]; then
    mm_explain "$sub" "${file#"$MM_VAULT"/}" /dev/null /dev/null </dev/null
  else
    mm_rel_project "$1" "${file#"$MM_VAULT"/}"
  fi
}

mmfs_backlinks() { mmfs_note_edges in "$1"; }
mmfs_links() { mmfs_note_edges links "$1"; }

mmfs_orphans() {
  LC_ALL=C awk -F '\t' '
    FILENAME==ARGV[1] {if ($9=="resolved" && $2!=$10) linked[$10]=1; next}
    NF==1 && $1 ~ /^brain\// && !($1 in linked) {print $1}
  ' "$MM_REL_DIR/rows" "$MM_REL_DIR/files"
}

mmfs_unresolved() { mm_rel_project missing; }

mmfs_move() { mm_relocate move "$1" "$2"; }
mmfs_rename() { mm_relocate rename "$1" "$2"; }
