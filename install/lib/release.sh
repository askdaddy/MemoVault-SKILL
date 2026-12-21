#!/usr/bin/env bash
# Explicit network operations only. Never run these from preflight.
MM_REPO=askdaddy/MemoVault-SKILL
MM_REMOTE="https://github.com/$MM_REPO.git"

# The GitHub latest endpoint excludes drafts and prereleases. Require the
# same guarantees when resolving an explicit version, including older tags.
mm_release_tag() {
  local want="$1" route=latest tag=""
  if [ -n "$want" ]; then
    mm_valid_version "$want" || return 1
    route="tags/v$want"
  fi
  if command -v gh >/dev/null 2>&1; then
    tag="$(gh api --hostname github.com "repos/$MM_REPO/releases/$route" \
      --jq 'select(.draft == false and .prerelease == false and .published_at != null) | .tag_name')" || return 1
  else
    command -v curl >/dev/null && command -v node >/dev/null ||
      { mm_log "release lookup requires gh or curl and Node.js"; return 1; }
    tag="$(curl -fsS --max-time 30 "https://api.github.com/repos/$MM_REPO/releases/$route" |
      node -e 'const r=JSON.parse(require("fs").readFileSync(0,"utf8"))
        if(r.draft===false && r.prerelease===false && r.published_at) console.log(r.tag_name)')" || return 1
  fi
  [ "$tag" != "${tag#v}" ] && mm_valid_version "${tag#v}" || return 1
  [ -z "$want" ] || [ "$tag" = "v$want" ] || return 1
  printf '%s' "$tag"
}

# Accept lightweight and annotated tags. Never infer a commit from a branch
# name in target_commitish, and never fall back to main on failure.
mm_tag_commit() {
  local tag="$1" refs sha re='^[0-9a-f]{40}$'
  refs="$(git ls-remote --exit-code "$MM_REMOTE" "refs/tags/$tag" "refs/tags/$tag^{}")" || return 1
  sha="$(printf '%s\n' "$refs" | awk -v t="refs/tags/$tag" '
    $2==t {base=$1} $2==t "^{}" {peeled=$1}
    END {if (base) print (peeled ? peeled : base)}')"
  [[ "$sha" =~ $re ]] || return 1
  printf '%s' "$sha"
}

mm_release_policy_enabled() {
  local enabled
  enabled="$(gh api --hostname github.com "repos/$MM_REPO/immutable-releases" --jq '.enabled')" || return 1
  [ "$enabled" = true ]
}

# The two releases predating GitHub attestations have reviewed commit pins.
# New releases need both repository-side immutability and a verified subject
# naming this package, tag and git commit. Never accept an asset digest alone.
mm_verify_release() {
  local tag="$1" sha="$2" expected immutable subject
  case "$tag" in
    v0.10.0) expected=487947dc30073b7f864debb331043fdd8111eb16 ;;
    v0.11.0) expected=6329596e5970aae362d9395516f7eb0906f5ff1f ;;
    *)
      [ "$(mm_vercmp "${tag#v}" 0.11.0)" = newer ] || return 1
      command -v gh >/dev/null 2>&1 ||
        { mm_log "install GitHub CLI with release verify support"; return 1; }
      immutable="$(gh api --hostname github.com "repos/$MM_REPO/releases/tags/$tag" \
        --jq 'select(.draft == false and .prerelease == false and .published_at != null and .immutable == true) | .tag_name')" || return 1
      [ "$immutable" = "$tag" ] || return 1
      subject="$(GH_HOST=github.com gh release verify "$tag" --repo "$MM_REPO" --format json \
        --jq '.verificationResult.statement.subject[] | select(.uri != null) | [(.uri | ascii_downcase), .digest.sha1] | @tsv')" || return 1
      [ "$subject" = "pkg:github/askdaddy/memovault-skill@$tag"$'\t'"$sha" ]
      return $?
      ;;
  esac
  [ "$sha" = "$expected" ]
}

mm_release_target() {
  local installed="$1" requested="$2"
  mm_valid_version "$installed" || { mm_log "invalid installed VERSION"; return 1; }
  RELEASE_TAG="$(mm_release_tag "$requested")" ||
    { mm_log "cannot resolve a published stable GitHub Release"; return 1; }
  RELEASE_SHA="$(mm_tag_commit "$RELEASE_TAG")" ||
    { mm_log "cannot resolve tag $RELEASE_TAG"; return 1; }
  mm_verify_release "$RELEASE_TAG" "$RELEASE_SHA" ||
    { mm_log "release identity verification failed for $RELEASE_TAG"; return 1; }
  case "$(mm_vercmp "${RELEASE_TAG#v}" "$installed")" in
    newer) RELEASE_STATUS=update-available ;;
    equal) RELEASE_STATUS=current ;;
    older) RELEASE_STATUS=ahead ;;
    *) return 1 ;;
  esac
  printf 'status=%s installed=%s tag=%s commit=%s\n' \
    "$RELEASE_STATUS" "$installed" "$RELEASE_TAG" "$RELEASE_SHA"
}
