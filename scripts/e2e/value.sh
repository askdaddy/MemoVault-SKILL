#!/usr/bin/env bash
# Offline only. Export one stream at a time. Never open a vault or a ledger.
set -uo pipefail
export LC_ALL=C
unset CDPATH
umask 077

fail() {
  printf 'value=unavailable reason=%s\n' "$1" >&2
  exit 2
}
digest() {
  if command -v sha256sum >/dev/null; then sha256sum
  else shasum -a 256
  fi | awk 'NR==1 && length($1)==64 {print $1; ok=1} END{if(!ok)exit 1}'
}

case "${1:-}" in
  blind|key) [ "$#" -eq 3 ] || fail usage ;;
  score) [ "$#" -eq 6 ] || fail usage ;;
  *) fail usage ;;
esac
here="$(cd -P -- "$(dirname "$0")" && pwd)" || fail driver
mode="$1"; input="$2"; seed="$3"; shift 3
[[ "$seed" =~ ^[1-9][0-9]{0,8}$ ]] || fail seed
[ -d "$input" ] && [ ! -L "$input" ] || fail input
root="$(mktemp -d /tmp/mv-value.XXXXXXXX)" || fail temporary
trap 'rm -rf "$root"' EXIT
trap 'exit 130' INT TERM HUP

# Freeze the exact bytes to be validated and consumed, including file
# boundaries. Review order is independent of the order of the returned votes.
i=0
for path in "$input/frames.tsv" "$input/tasks.tsv" "$input/extracts.tsv" "$@"; do
  i=$((i+1))
  [ -f "$path" ] && [ ! -L "$path" ] && [ -r "$path" ] || fail input
  cat < "$path" > "$root/$i" 2>/dev/null || fail input
  tr -d '\000' < "$root/$i" | cmp -s - "$root/$i" || fail input
  iconv -f UTF-8 -t UTF-8 < "$root/$i" > /dev/null 2>&1 || fail input
done
batch="$(
  { printf 'value-v1\n%s\n' "$seed"
    for f in 1 2 3; do digest < "$root/$f" || exit 1; done
  } | digest
)" || fail digest
set -- "$root/1" "$root/2" "$root/3"
if [ "$mode" = score ]; then
  set -- -f "$here/value-score.awk" "$@" "$root/4" "$root/5" "$root/6"
fi
awk -F '\t' -v seed="$seed" -v batch="v1-$batch" -v mode="$mode" \
  -f "$here/value.awk" "$@" > "$root/out" || fail invalid_records
cat "$root/out"
