#!/usr/bin/env bash
# Use the caller's trusted targets.sh. Read only data from the candidate tree.
# Print "agent revision header body" newest first per agent, or fail without
# emitting a partial catalog. Status 2 means no supported SHA-256 utility.
mm_protocol_catalog() (
  local tree="$1" dir agent file targets="" hashes
  local -a files sha
  export LC_ALL=C
  unset CDPATH GLOBIGNORE
  for dir in "$tree" "$tree/install" "$tree/install/adapters" "$tree/install/adapters/history"; do
    [ ! -L "$dir" ] && [ -d "$dir" ] && [ -r "$dir" ] && [ -x "$dir" ] || return 1
  done
  cd -- "$tree/install/adapters" || return 1
  shopt -s nullglob
  files=(_protocol.md history/*.md history/*.mdc)
  for agent in $(mm_target_list); do
    [ "$(mm_target_kind "$agent")" != native ] || continue
    file="$(mm_target_adapter "$agent")" || return 1
    files+=("$file")
    targets="$targets $agent:$file"
  done
  # Never open a path supplied by the manifest. Hash the known files in one
  # pass, with simple relative names so both tools have identical output.
  for file in protocol.tsv "${files[@]}"; do
    case "$file" in *[!a-z0-9_./-]*) return 1 ;; esac
    [ ! -L "$file" ] && [ -f "$file" ] && [ -s "$file" ] && [ -r "$file" ] || return 1
  done
  if command -v sha256sum >/dev/null 2>&1; then
    sha=(sha256sum)
  elif command -v shasum >/dev/null 2>&1; then
    sha=(shasum -a 256)
  else
    return 2
  fi
  # BSD awk can truncate a record at a NUL before field validation.
  tr -cd 'a-z0-9_./\t\n-' < protocol.tsv | cmp -s - protocol.tsv || return 1
  hashes="$("${sha[@]}" "${files[@]}")" || return 1
  printf '%s\n' "$hashes" | awk -v targets="$targets" '
    BEGIN {
      n = split(targets, names, " ")
      for (i=1; i<=n; i++) {
        split(names[i], a, ":")
        names[i] = a[1]
        current[a[1]] = a[2]
      }
      current["body"] = "_protocol.md"
    }
    function reject() { bad = 1; exit 1 }
    FILENAME == "-" { hash[$2] = $1; next }
    FILENAME == "protocol.tsv" {
      if (split($0, f, "\t") != 4 || f[1] !~ /^r[1-9][0-9]*$/) reject()
      r = substr(f[1], 2) + 0
      key = f[2]
      path = f[3]
      if (r < last || r > last+1 || !(key in current) || (r,key) in change) reject()
      old = "history/" f[1] (key == "body" ? ".md" : "-" current[key])
      if (path != current[key] && path != old) reject()
      if (seen[path]++ || length(f[4]) != 64 || f[4] !~ /^[0-9a-f]+$/ ||
          "x" f[4] != "x" hash[path]) reject()
      change[r,key] = path
      latest[key] = path
      last = r
      next
    }
    # Compare whole template pairs with the same line endings and separator
    # as the renderer. A different file split cannot disguise a duplicate.
    { text[FILENAME] = text[FILENAME] $0 "\n" }
    END {
      if (bad) exit 1
      # The first four shared revisions are the supported release baseline.
      for (r=1; r<=4; r++) if (!change[r,"body"]) exit 1
      for (path in hash) if (!seen[path]) exit 1
      for (key in current) if (!change[1,key] || latest[key] != current[key]) exit 1
      for (i=1; i<=n; i++) {
        agent = names[i]
        for (r=1; r<=last; r++) {
          if (!change[r,agent] && !change[r,"body"]) continue
          if (change[r,agent]) h = change[r,agent]
          if (change[r,"body"]) b = change[r,"body"]
          if (used[agent, text[h] "\n" text[b]]++) exit 1
          rows[agent] = agent " r" r " " h " " b "\n" rows[agent]
        }
      }
      for (i=1; i<=n; i++) printf "%s", rows[names[i]]
    }
  ' - protocol.tsv "${files[@]}" || return 1
)

# Older installers predate protocol checks. A new installer needs a complete
# offline checker and reference set before any existing installation is moved.
mm_validate_protocol_package() {
  local tree="$1" file
  for file in "$tree" "$tree/install"; do
    [ ! -L "$file" ] && [ -d "$file" ] || return 1
  done
  file="$tree/install/install.sh"
  [ ! -L "$file" ] && [ -f "$file" ] && [ -s "$file" ] && [ -r "$file" ] || return 1
  grep -Fq -- '--check-protocol' "$file" || { [ "$?" = 1 ] && return 0; return 1; }
  [ ! -L "$tree/install/lib" ] && [ -d "$tree/install/lib" ] || return 1
  for file in "$tree"/install/{targets.sh,lib/{resolve,catalog,protocol}.sh}; do
    [ ! -L "$file" ] && [ -f "$file" ] && [ -s "$file" ] && [ -r "$file" ] || return 1
  done
  mm_protocol_catalog "$tree" >/dev/null
}
