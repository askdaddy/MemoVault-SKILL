# Releasing MemoVault

## Prepare the release

Use a full clone of `askdaddy/MemoVault-SKILL`. The maintainer needs git,
GitHub CLI authenticated for the repository, macOS with system Bash, and
Docker with the `debian:13` image. The packaged runtime remains local.

1. Follow the project approval process. Pick `MAJOR.MINOR.PATCH` in
   `VERSION`. Use a patch for compatible fixes and at least a minor bump for
   agent contract changes. Use a stable version without a prefix or suffix.
2. Run `./scripts/release.sh sync` to update the skill frontmatter, both
   README tables and the global install pins. Move the approved notes under
   `## [X.Y.Z] - YYYY-MM-DD` in `CHANGELOG.md`. Leave `[Unreleased]` empty.
3. Run `./scripts/release.sh check`, inspect the diff and test the candidate.
   Review and merge it. Obtain the full **merge commit** from remote main.

## Release identity

Enable [immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases)
separately with the repository owner's approval before publishing.
The publication command only checks this setting. It stops before pushing
a tag if the setting is off or unreadable. After publication it checks the
signed GitHub Release subject against the repository, tag and tested SHA.
If the proof is delayed, check the existing release with `gh release verify`.
Do not re-publish, move a tag, or install until verification succeeds.

Two historical releases have explicit pins in `install/lib/release.sh`.

| Release | Reviewed commit |
|---|---|
| v0.10.0 | `487947dc30073b7f864debb331043fdd8111eb16` |
| v0.11.0 | `6329596e5970aae362d9395516f7eb0906f5ff1f` |

No later release may use this exception. GitHub's attestation establishes
the identity of the release. It does not audit the contents or the npm CLI.

## Verify the final commit

In a clean checkout on main, run the following after the merge. Resolve
local edits before fast-forwarding. Do not repoint an existing tag.

```bash
git fetch origin main --tags
git merge --ff-only origin/main
sha="$(git rev-parse origin/main)"
./scripts/release.sh verify "$sha"
```

The verifier compares HEAD with GitHub main before and after testing.
It exports the candidate and previous stable tag from git. The two test
runs use temporary homes and vaults, one on macOS and one in a Linux
container with networking disabled. Each runs installation checks, the
shell harness, the five protocol scenarios and `eval --limit 5`. All
20 cases must match the previous release byte for byte, with an unchanged
caller ledger and matching results across platforms. A ranking change
requires a separately reviewed baseline change. Report false returns
separately from positive hits.

A successful run writes a local report under the current worktree's git
directory at `memovault-releases/<sha>.log`. Review both summaries.
An old report cannot authorize another commit, version or baseline.
This is a local maintainer check. GitHub branch protections are separate.

## Publish and verify

With explicit release approval, in the same checkout and shell, run

```bash
./scripts/release.sh publish "$sha"
```

This verifies metadata and the report, pushes only `vX.Y.Z` at the tested
commit and creates a non-draft stable GitHub Release marked latest.
The release body contains the dated changelog section and verification
summary. The final checks resolve the latest and exact Release, peel the
remote tag and check main again.

If main changes, stop and verify the new commit. If the push succeeded
but creation failed, inspect GitHub first. Retry only if the tag still
resolves to the verified SHA and no Release was published. Never force
a tag, overwrite another release or assume a failed final lookup means
the publish operation failed. Correct a published defect in a new version.

## Install separately

Publication does not update any local installation. With installation
approval, follow [Upgrade](INSTALL.md#8-upgrade). Compare the global
skills.sh lock ref and commit with the remote tag. Check `version`,
`preflight` and `check-update`. Use a temporary `AGENT_MEMO_VAULT` for
`health`, trace and miss checks and the 20-case evaluation. Verify local
configuration and unrelated skills against the pre-install snapshot.
