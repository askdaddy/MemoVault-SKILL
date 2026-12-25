#!/usr/bin/env bash
# Maintainer commands. Fail on any failed check, including a broken pipeline.
set -euo pipefail
cd "$(dirname "$0")/.."
. install/lib/resolve.sh
. install/lib/release.sh
. install/targets.sh
. install/lib/catalog.sh
mm_log() { printf 'release: %s\n' "$*" >&2; }
fail() { mm_log "$*"; exit 1; }
mode="${1:-check}"
mm_protocol_catalog "$PWD" >/dev/null || {
  [ "$?" != 2 ] || fail "protocol check requires sha256sum or shasum"
  fail "invalid protocol catalog"
}
if [ "$mode" = check-protocol ]; then
  [ "$#" = 1 ] || fail "unexpected argument"
  echo "protocol_catalog=ok"
  exit 0
fi
version="$(cat VERSION)"
mm_valid_version "$version" && [ "$(wc -l < VERSION | tr -d ' ')" = 1 ] ||
  fail "expected one MAJOR.MINOR.PATCH line in VERSION"
tag="v$version"
sha="${2:-}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/memovault-release.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

# Generate just the version fields. Changelog text and date need human review.
metadata() {
  local file
  mkdir -p "$tmp/docs"
  for file in SKILL.md README.md README_CN.md docs/INSTALL.md; do
    awk -v ver="$version" '
      /^version: / && FILENAME=="SKILL.md" { $0="version: "ver; n++ }
      /^\| (Version|版本) \| / && FILENAME!="SKILL.md" {
        if (sub(/`[^`]*`/, "`"ver"`")) n++
      }
      /MemoVault-SKILL#v/ {
        if (sub(/MemoVault-SKILL#v[0-9.]+/, "MemoVault-SKILL#v"ver)) pins++
      }
      {print}
      END {
        if (FILENAME!="docs/INSTALL.md" && n!=1) exit 1
        if (FILENAME!="SKILL.md" && pins!=1) exit 1
      }
    ' "$file" > "$tmp/$file" || fail "missing or ambiguous version in $file"
    if [ "$mode" = sync ]; then
      cat "$tmp/$file" > "$file"
    else
      cmp -s "$file" "$tmp/$file" || fail "stale $file, run scripts/release.sh sync"
    fi
  done
}

notes() {
  awk -v heading="## [$version]" '
    /^## / {
      emit=0
      if (++sections==1 && $0!="## [Unreleased]") exit 1
      if (sections==2 && index($0,heading" - ")!=1) exit 1
      if (index($0,heading" - ")==1) {
        if (length($0)!=length(heading)+13 || $NF !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) exit 1
        found++; emit=1
      }
      next
    }
    sections==1 && NF {exit 1}
    emit {print; if (/^- /) bullets++}
    END {if (found!=1 || !bullets) exit 1}
  ' CHANGELOG.md > "$tmp/notes" || fail "expected empty Unreleased and a dated $version section"
}

remote_main() {
  [ -n "$sha" ] && [ "$(git rev-parse HEAD)" = "$sha" ] &&
    [ -z "$(git status --porcelain)" ] || fail "expected a clean checkout of the full SHA"
  case "$(git remote get-url --push origin)" in
    "git@github.com:$MM_REPO.git"|"$MM_REMOTE"|"${MM_REMOTE%.git}") ;;
    *) fail "unexpected origin push URL" ;;
  esac
  [ "$(git ls-remote --exit-code "$MM_REMOTE" refs/heads/main | cut -f1)" = "$sha" ] ||
    fail "remote main differs from $sha"
}

run_gates() {
  local baseline previous linux_pid result=0
  baseline="$(mm_release_tag '')"
  previous="$(mm_tag_commit "$baseline")"
  mm_verify_release "$baseline" "$previous" || fail "untrusted baseline release"
  [ "$(mm_vercmp "$version" "${baseline#v}")" = newer ] || fail "version must exceed $baseline"
  [ "$(git rev-parse "$baseline^{commit}")" = "$previous" ] || fail "fetch the published tag first"
  [ "$(uname -s)" = Darwin ] || fail "run on macOS with Docker for the Linux gate"
  echo "target=$sha baseline=$baseline commit=$previous"
  git archive --prefix=src/ "$sha" | tar -xf - -C "$tmp"
  git archive --prefix=baseline/ "$previous" | tar -xf - -C "$tmp"
  (
    COPYFILE_DISABLE=1 tar --no-xattrs -C "$tmp" -cf - src baseline |
      docker run --rm --network none -i -w /qa debian:13 \
        bash -ec 'tar xf - && bash src/scripts/e2e/accept-release.sh "$@"' bash "$sha" "$version"
  ) > "$tmp/linux.log" 2>&1 &
  linux_pid=$!
  /bin/bash "$tmp/src/scripts/e2e/accept-release.sh" "$sha" "$version" > "$tmp/macos.log" 2>&1 || result=1
  wait "$linux_pid" || result=1
  cat "$tmp/macos.log" "$tmp/linux.log"
  [ "$result" = 0 ] || fail "release checks failed"
  for platform in macos linux; do
    grep -qx "SHA=$sha" "$tmp/$platform.log"
    grep -qx 'per_case_and_ledger=PASS' "$tmp/$platform.log"
    grep '^case=' "$tmp/$platform.log" > "$tmp/$platform.cases"
  done
  cmp "$tmp/macos.cases" "$tmp/linux.cases"
  remote_main
  mkdir -p "$(dirname "$report")"
  cat "$tmp/macos.log" "$tmp/linux.log" > "$report"
  printf 'verified %s %s %s %s\n' "$sha" "$tag" "$baseline" "$previous" >> "$report"
  echo "report=$report"
}

publish() {
  local baseline previous existing
  baseline="$(mm_release_tag '')"
  previous="$(mm_tag_commit "$baseline")"
  mm_verify_release "$baseline" "$previous" || fail "untrusted baseline release"
  [ -s "$report" ] && [ "$(tail -1 "$report")" = "verified $sha $tag $baseline $previous" ] ||
    fail "run verify on this SHA with the current stable baseline first"
  mm_release_policy_enabled ||
    fail "repository release immutability must be enabled before tagging"
  existing="$(git ls-remote "$MM_REMOTE" "refs/tags/$tag" "refs/tags/$tag^{}")"
  if [ -n "$existing" ]; then
    [ "$(mm_tag_commit "$tag")" = "$sha" ] || fail "conflicting remote tag"
  else
    if git show-ref --verify --quiet "refs/tags/$tag"; then
      [ "$(git rev-parse "refs/tags/$tag^{commit}")" = "$sha" ] || fail "conflicting local tag"
    else
      git tag "$tag" "$sha"
    fi
    git push origin "refs/tags/$tag:refs/tags/$tag"
  fi
  [ "$(mm_tag_commit "$tag")" = "$sha" ] || fail "remote tag verification failed"
  remote_main
  sed "s|(docs/|(https://github.com/$MM_REPO/blob/$tag/docs/|g" "$tmp/notes" > "$tmp/public"
  {
    printf '\n### Verification\n\n'
    printf 'Verified commit `%s` against `%s` on macOS and Linux.\n\n' "$sha" "$baseline"
    printf '```text\n'
    grep -E '^(Darwin |Linux |=== e2e summary|protocol=|hit_at_k=|top1=|per_case_and_ledger=)' "$report"
    printf '```\n'
  } >> "$tmp/public"
  GH_HOST=github.com gh release create "$tag" --repo "$MM_REPO" --verify-tag --target "$sha" --latest \
    --title "MemoVault $tag" --notes-file "$tmp/public"
  [ "$(mm_release_tag '')" = "$tag" ] && [ "$(mm_release_tag "$version")" = "$tag" ] &&
    [ "$(mm_tag_commit "$tag")" = "$sha" ] || fail "verify published release on GitHub"
  mm_verify_release "$tag" "$sha" ||
    fail "Release created but verification is pending or failed. Check the existing release before proceeding"
  remote_main
  echo "published=$tag commit=$sha"
}

case "$mode" in
  sync|check) [ "$#" -le 1 ] || fail "unexpected argument" ;;
  verify|publish) [ "$#" = 2 ] || fail "expected full main SHA" ;;
  *) fail "usage: scripts/release.sh sync|check|check-protocol|verify SHA|publish SHA" ;;
esac
metadata
if [ "$mode" = sync ]; then exit 0; fi
notes
echo "metadata=$tag"
if [ "$mode" = check ]; then exit 0; fi
remote_main
report="$(git rev-parse --absolute-git-dir)/memovault-releases/$sha.log"
if [ "$mode" = verify ]; then run_gates; else publish; fi
