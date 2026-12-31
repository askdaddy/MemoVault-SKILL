# Changelog

All notable changes to MemoVault are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
This project uses `VERSION` (`MAJOR.MINOR.PATCH`). Breaking changes to the
agent contract bump MINOR at minimum.

Process decisions and RIPER phases live in `docs/RIPER.md`. This file is the
human-facing release log. Every agent change in this repository must add an
entry here in the same Execute (`AGENTS.md` section 5): use `[Unreleased]`
unless `VERSION` also bumps, in which case add `## [x.y.z] - YYYY-MM-DD`.

## [Unreleased]

### Added

- Prepare shuffled review packets for paired, local knowledge evaluations.
  Compare link value and task help at fixed, equal and natural budgets.
  Private exposure tables stay separate from curated excerpts (#56).

- Opt into a local graph-off comparison with tracked `recall --paired`.
  Inspect added citations, full-text rank changes, displacement and byte
  costs with read-only `observe --reuse`. Offline controls test attribution.
  Benefits for real answers remain unverified (#46).

- Follow up to two links with read-only `explore <note> --hops 2 --explain`.
  Check the source of each step, alternative paths and expansion limits.
  Default recall stays at one hop. Compare exploration and an experimental
  query policy on isolated fixtures, with separate latency reports (#45).

- Find unlinked notes from an existing note or a bounded stdin draft with
  read-only `related --json`. Inspect shared evidence before deciding whether
  to link. Protocol r5 keeps the existing read budget and capture consent
  rules. Compare hidden pairs and labeled drafts offline (#44).
- Inspect author-written relations, supporting passages and byte ranges
  with `--json --explain` on recall, links and backlinks. Compare explanation
  coverage on isolated snapshots without changing recall ranks (#43).
- Compare local recall versions on the same isolated corpus with a
  development-only graph fixture, ranking and discovery reports, and
  paired ring and dense latency measurements (#41).

- Explain protocol drift with `--check-protocol --source-spelling DIR`
  when a trusted original path names the same installation and reproduces
  a current or historical template exactly. Keep exit 1 and manual review.
- Check installed agent instructions offline with the installer option
  `--check-protocol`. Compare one or all ten targets, distinguish known
  older revisions from local changes and report safe next steps. Client
  loading remains unverified until checked in a fresh session.
- Package protocol revisions r1 through r4 and validate current and
  historical templates with `./scripts/release.sh check-protocol` and
  the release metadata checks.

### Changed

- Protect direct recall hits and balance outgoing and incoming neighbors
  within existing graph positions. Keep the default limit and the
  full-text-only order unchanged (#42).

- Validate required protocol files before replacing an installation with
  a package that supports the check. Keep older packages compatible and
  preserve existing agent rules on stable upgrades.
- Document structural verification, local previews and rollback separately.
  Clarify Copilot managed blocks and Claude-only inline installation.

### Fixed

- Report a single `catalog_invalid` diagnostic and exit 2 when an offline
  protocol check cannot load its required modules or functions. Prevent
  truncated function names from invoking commands on the caller's PATH.
- Recognize an in-place installation even when directory names contain
  parent segments. This prevents copying a source tree over itself.
- Check path components before following parent segments and report
  catalog read failures separately from changes to agent instructions.

## [0.12.0] - 2026-12-23

### Added

- Share local Markdown memory across agents and check directory access
  and search availability offline with `doctor`. Keep `preflight` compatible.
- Introduce a shared, byte-addressable relation scanner for local Markdown
  and Wiki links. Report ambiguous titles and aliases instead of selecting
  a note by filesystem order.
- Record optional caller, helper version, graph mode and ranked candidate
  origins in the existing recall event. Report exposure and use by position.
- Compare adjacent rolling windows with read-only `observe`. Group by
  caller or candidate origin and export an aggregate JSON report.
- Pair graph-on and graph-off recall with `eval --compare-graph`. Measure
  cold CLI process latency on synthetic rings with `bench`.

### Changed

- Use exact local links for graph queries, one-hop recall, orphan counts
  and promotion suggestions. Flag orphan deltas across counting methods.
- Preserve supported local Markdown and Wiki links when moving or renaming
  a note. Verify staged changes and retain recovery data if rollback fails.
- Carry task and attempt identifiers through supported automatic recalls.
  Attribute reads and citations by the unique resolved candidate path,
  including references by title or alias. Existing rules stay in place.
- Report miss coverage and count each tracked miss once as recovered,
  followed without recovery or without an observed follow-up.
- Align the agent command inventory and architecture guide with the CLI,
  including aliases and the two lines of `preflight` output. Pin installation
  and upgrade examples to v0.12.0.

### Fixed

- Resolve original titles literally across reads, writes and citations.
  Keep numeric names distinct and enforce recall filters on CRLF notes.
- Protect fenced examples in blockquotes, preserve links after stray
  brackets and quote special titles. Reject unclosed headers before relocation
  and stop a rename before it would discard an inline title comment.
- Match read and citation events by confirmed note identity. Parse
  recall results consistently when query text resembles ledger fields.
- Limit grep output at the source, count independent evaluation targets
  consistently and distinguish unreadable directories from unsafe paths.

### Upgrade notes

- Existing Markdown vaults need no migration. Use explicit paths for
  ambiguous titles. Pause other writers during moves and renames. Keep
  recovery files if a rollback cannot finish.
- Older ledger rows may lack caller or origin data. Check trace coverage
  and `hint=orphan_baseline_changed` before comparing periods. Upgrades
  preserve existing agent rules. Refresh managed instructions separately.
- In the 20-case fixture, graph expansion raises Top 5 from 15/17 to
  17/17. Both gains refer to one independent target. Both modes return
  a candidate for 1 of the 3 no-answer cases.

## [0.11.1] - 2026-12-21

### Changed

- Pin installation and upgrade examples to v0.11.1. The new helper checks
  GitHub Release attestations for v0.11.1 and later targets.

### Security

- Identify the skills.sh installation by directory identity even with an
  aliased home path. Render special characters literally in agent paths,
  tag and backlink output.

- Replace dynamic shell evaluation with explicit health snapshot fields.
  Missing, malformed, duplicated or oversized values produce an unavailable
  delta without dropping other measurements. Recall evaluation is unchanged.

- Label retrieved content as untrusted in optional JSON Lines output and
  in the agent protocol. Preview and refresh one existing managed protocol
  block independently of the skill and vault.

- Verify historical commit pins or signed GitHub Release attestations and
  immutable tags before upgrades. Compare skills.sh files with the selected
  commit before running them. Require a complete trusted installer tree.
  Check repository immutability before tagging and verify after publication.

- Enforce physical vault boundaries on note references, creation, moves,
  link rewrites, indexes and local observation files. Validate the evaluation
  fixture separately and reject unsafe destinations before creating folders.
  Accept normalized parent segments in the configured vault root only.

## [0.11.0] - 2026-12-16

### Changed

- Default upgrades now follow published stable GitHub Releases. Verify the
  selected tag and commit, keep the vault settings and agent configuration,
  and back up the previous installation for recovery. Global skills.sh
  installs use a pinned ref and verify the lock. Local trees remain opt-in.

### Added

- Add offline `version`, explicit `check-update`, preview and version-pinned
  upgrades. Document global installation, recovery and the maintainer release
  workflow. Check version metadata and gate publication on macOS and Linux
  E2E and an unchanged 20-case evaluation at the remote main commit.

- Report repeated misses and direct follow-ups separately from the existing
  capture heuristic. The local `misses` command shows opt-in query details.
  Includes versioned keys, compatibility checks and reporting examples (#4).

- Add optional `--trace T.A` to recall, read and cite. Health and stats show
  trace coverage and independent read and citation conversion among tracked
  hits. Existing event totals, snapshots and rankings keep their meaning.
  Includes mixed-ledger and isolation tests, usage and reporting guidance (#3).

- Archive the v0.10.0 vault self-check in
  [2026-11-26T08-02-44Z.md](docs/health-reports/2026-11-26T08-02-44Z.md),
  with a comparison against the September report and the last pre-upgrade
  snapshot under both calendar-date and rolling 168-hour windows.

## [0.10.0] - 2026-11-26

### Changed

- `health` and `stats` use adjacent rolling 168-hour UTC windows. Existing field
  names and formulas remain available. Reports expose boundaries, ledger
  status, skipped timestamps, and raw counts. Window deltas require matching
  snapshot modes.

### Added

- The read-only recall evaluation includes 20 fixtures, exact title or path
  matching, Top 1 and Top 5, and a separate count of false returns for queries
  with no answer.

- Dated vault self-check reports under `docs/health-reports/` (Chinese), with
  generation rules and a fixed section list in `docs/health-reports/README.md`.
  Filenames use UTC ISO timestamps (`YYYY-MM-DDTHH-MM-SSZ.md`). Instances:
  `2026-09-01T01-56-50Z.md` (0.8.0), `2026-09-08T03-00-48Z.md` (0.9.0),
  `2026-09-09T02-48-17Z.md` (0.9.0), `2026-09-18T03-13-24Z.md` (0.9.1).

## [0.9.1] - 2026-09-09

### Fixed

- `recall` parses `--limit` / `--no-graph` / `--include-superseded` before or
  after the query. `recall --limit 5 "tokens"` no longer logs `q=--limit`.
  `recall --limit N` without a query exits nonzero.

### Changed

- Protocol: when a recall hit materially affects the answer, `read` then
  `cite`. Do not cite unused start-of-turn hits.


## [0.9.0] - 2026-09-04

### Added

- `snip` / `snippet` subcommands for a vault-local CLI snippet library (pet
  semantics: description, command, tags, `<name=default>`). Helper never
  executes stored commands.
- Optional `kind: snippet` (default heat `growing`, home `brain/snippets/`).
- Default `recall` / `search` exclude snippets; `search --include-snippet` and
  `search --kind snippet` include them.
- `health` field `kind_snippet=` (not counted in `kind_other`).

## [0.8.0] - 2026-08-28

### Added

- `recall` token-OR: whitespace tokens are fixed-string matches; notes rank by
  how many tokens hit, then existing graph RRF + heat/kind.
- Ledger `event=recall` field `token_n=`.
- `health` field `wide_query_7d` and `hint=wide_query` (5+ recalls in the
  window with `token_n>=4`).
- `health` efficacy block after `wide_query_7d=`: `moc_count`, `read_7d`,
  `feedback_7d`, `distill_7d`, `use_rate`, `hit_unused_7d`,
  `read_uncited_7d`, token-n buckets (`recall_n1_*` / `recall_n23_*` /
  `recall_n4_*` / `recall_nunk_7d`), previous 7-day window (`*_prev` /
  `recall_hit_rate_prev7d`), `summary=`, `hint=low_use`.
- Vault-local `.memovault/health-snap.log` (keep 200) and `delta_<key>=`
  versus the previous snapshot.
- Eval fixture case `c3` (scattered PERC / copyback / RAID / 换盘 SOP).
- Charter (`AGENTS.md`) requires every agent change to update this changelog
  in the same Execute. `docs/DEVELOPMENT.md` versioning matches.

### Changed

- Protocol: recall with 1-3 distinctive tokens; on miss, retry the shortest
  token then `search`. Installed agents pick this up only after `upgrade`.
- `capture_after_miss_7d` counts a capture only when an earlier miss shares
  title tokens or falls within 30 minutes (no same-UTC-day bagging).
- Default `recall` omits domain MOC indexes (`_*-MOC.md`) so evergreen maps
  cannot crowd out leaf notes after token-OR. `search` and `moc` still list
  them. Use `search` or `moc <domain>` when you want the map.

### Fixed

- `mm_obs_field` now reads the first ledger key (`ts=`) correctly, so `*_7d`
  health windows are real 7-day windows.

## [0.7.2] - 2026-08-14

### Added

- Ledger `event=search` for the public `search` subcommand (unique-note `hits`;
  zero-hit searches still log; `dedupe` internal retrieval is not logged).
- `health` / `stats` fields: `kind_other_pct`, `search_7d`, `recall_hits_7d`,
  `recall_hit_rate`, `capture_after_miss_7d`, `cite_7d`, `recapture_new_dup`.
- Hints: `low_recall_hit_rate`, `capture_after_miss`, `high_kind_other`.
- Charter and guide alignment with the shipped helper (`AGENTS.md`,
  architecture, classification, development).

### Changed

- Protocol / `SKILL.md` Health: prefer the new hints and metrics. Installed
  agents pick this up only after `upgrade`.

### Deprecated

- `cite_rate` and `recapture_dup` keep their original formulas but are marked
  deprecated. Prefer `recall_hit_rate` + `cite_7d` and `recapture_new_dup`.
- `hint=low_cite_rate` is legacy: ignore it when a new hint is present.

## [0.7.1] - 2026-08-11

### Fixed

- `upgrade` copies `install/` into the skill tree so `memovault upgrade` can
  find the installer.
- Upgrade picks the newest complete tree (`VERSION`); tie-break ROOT >
  `.source-origin` > cache.
- Existing `env.sh` is preserved by default; ambient `AGENT_MEMO_VAULT` is not
  baked in on upgrade.
- Version gate: newer upgrades; equal needs `--force`; older refuses unless
  `--force`.

## [0.7.0] - 2026-08-11

### Added

- Optional `status: superseded` and `supersede <old> <new>`.
- Default `search` / `recall` skip superseded notes (`--include-superseded` to
  include).
- `feedback <title> +1|-1` (ledger only).
- `dedupe` and `suggest` (promote / near-duplicate hints; no mutations).
- `recall` one-hop graph neighbors + RRF merge (`--no-graph` to disable).
- `eval` recall hit@k gate on a fixture vault.

## [0.6.1] - 2026-08-11

### Fixed

- `health` L1/L2 semantics: domain counts, `provenance_pct`, `skill_reuse`
  limited to `kind: skill`, soft `hint=` lines.
- e2e coverage for filters, daily exclusion, ledger-write failure, and
  `--verify` without templates.
- Upgrade prefers a newer installer ROOT over a stale curl cache
  `.source-origin`.

## [0.6.0] - 2026-08-10

### Added

- Ranked `recall` (heat/kind; excludes `kind: raw` by default).
- `search` filters: `--domain`, `--kind`, `--heat`, `--include-raw`.
- `cite`, `health` / `stats`, `ledger:rotate`.
- `distill` from raw into `atom` / `scenario` with `sources` and a backlink.
- Ledger at `$AGENT_MEMO_VAULT/.memovault/ledger.log`.

### Changed

- Always-on protocol: recall first, then budgeted `read`, then capture.
- Agent L0 is `kind: raw` (typically `brain/inbox/`), not `daily/`.

### Deprecated

- `daily` / `daily:append` remain for humans; they are not the agent capture
  path.
- Vault `templates/` are optional Obsidian Templates, not the agent write
  source.

## [0.5.1] - 2026-08-05

### Added

- One-line remote install: `curl .../install/install.sh | bash` (no prior
  clone). Syncs `~/.cache/memovault/repo` then re-execs.
- No flags now means `--all` (source + every agent).

## [0.5.0] - 2026-08-04

Breaking: the helper no longer calls the Obsidian CLI.

### Added

- Link-safe `rename` via `scripts/lib/rewrite.sh` (rewrites `[[wikilinks]]`;
  skips fenced code; aliases participate).
- Official platforms: macOS and Linux; Windows via WSL2 only.

### Changed

- Single shell/filesystem runtime. Notes are plain markdown under
  `$AGENT_MEMO_VAULT`.
- `preflight` prints `runtime=shell` (`mode=fs` and `forced=0` are transitional).
- e2e gate is a single shell phase (no Obsidian required).

### Deprecated

- `MM_FORCE_FS` and `install.sh --force-fs` are accepted and ignored.
- `--register-vault` is optional for human browsing only.

### Removed

- `scripts/lib/cli.sh` and all Obsidian binary / GUI probes.

## [0.4.1] - 2026-08-03

### Added

- Optional `kind`: `raw`, `atom`, `scenario`, `persona`, `skill`.
- Distill / provenance protocol (`sources` plus body `[[wikilinks]]`).
- Skill SOP notes under `brain/skills/` (`--kind skill` defaults to `growing`).
- Dual-mode e2e harness and `skills/testing-memovault` (later replaced by the
  0.5.0 single shell gate).

## [0.3.1] - 2026-07-29

### Added

- Installer writes `env.sh`; helper sources it so every caller gets the vault
  path without exporting env vars.
- `install.sh --force-fs` (later a no-op in 0.5.0).

## [0.3.0] - 2026-07-28

### Added

- `MM_FORCE_FS` headless short-circuit (later ignored; runtime is always shell).
- `upgrade` subcommand (re-sync skill source and re-inject adapters).

## [0.1.0] - 2026-07-13

### Added

- Initial skill: capture, search, tags, graph, organize, install adapters,
  always-on memory protocol, self-contained source under
  `~/.agents/skills/memovault/`.
