# AGENTS.md

This file is the entry point for any coding agent working in this repository.
It defines what the project is, how it is built, and the working process every
change must follow.

Human contributors: read this too. It is the project charter.

---

## 1. Project identity

**MemoVault** is a pure local filesystem skill. It teaches coding agents how to
share knowledge in a local Markdown directory using bash commands. No Obsidian plugin is
required, and the Obsidian desktop app / CLI is not a runtime dependency: the
helper reads and writes plain markdown directly under `$AGENT_MEMO_VAULT`.
Humans may open the same vault in Obsidian for browsing.

- Skill name: `memovault`
- Knowledge vault (Obsidian vault, optional for browsing): `~/.agent-memo-vault/`
- Vault path override env var: `AGENT_MEMO_VAULT` (default `~/.agent-memo-vault`)
- Canonical skill source after install: `~/.agents/skills/memovault/`
- Heat tiers (no symbols): `seedling`, `growing`, `evergreen`
- Supported platforms: macOS and Linux (bash 3.2 compatible subset); Windows
  via WSL2 running the same bash scripts (no native PowerShell business logic)

## 2. Naming contract (do not deviate)

| Concept | Value |
|---|---|
| Skill name / `name` field | `memovault` |
| Agent skill subdirectory | `memovault/` |
| Skill source dir (home) | `~/.agents/skills/memovault/` |
| Knowledge vault dir | `~/.agent-memo-vault/` |
| Env var (vault path) | `AGENT_MEMO_VAULT` |
| Obsidian registered vault name | `agent-memo-vault` |
| Helper script | `scripts/memovault.sh` |

Hard constraints:
- No emoji anywhere: files, comments, docs, scripts, chat output. Plain text only.
- The skill never writes outside `$AGENT_MEMO_VAULT` (the vault). All vault
  operations resolve this path first.

## 3. Repository layout

```
AGENTS.md              entry point (this file)
CLAUDE.md              pointer to AGENTS.md for Claude Code
README.md              human overview
CHANGELOG.md           human-facing release log (Keep a Changelog)
SKILL.md               canonical skill definition (source of truth, gets installed)
docs/
  ARCHITECTURE.md      single shell layer, data flow, ledger/health
  CLASSIFICATION.md    domain + heat classification scheme
  CLI-REFERENCE.md     optional Obsidian CLI reference (humans; not a runtime dependency)
  DEVELOPMENT.md       how to extend: adapters, phases, vector search slot
  RIPER.md             SDD-RIPER process record (spec + decisions)
  INSTALL.md           per agent install guide
  health-reports/      vault self-check reports (README = format spec)
  superpowers/         approved specs and implementation plans
scripts/
  memovault.sh         entry: preflight + subcommand dispatch
  lib/path.sh          physical root and path checks
  lib/output.awk       untrusted retrieval records for --json
  lib/fs.sh            vault markdown runtime (heredoc, rg/grep, awk)
  lib/relations.sh     build the per-command note catalog and graph
  lib/relations.awk    resolve Wiki and local Markdown links with byte spans
  lib/explore.awk      bounded two-hop paths and per-step evidence
  lib/rewrite.sh       stage, check and recover moves and renames
  lib/rewrite.awk      render link and title edits
  lib/classify.sh      domain/heat/MOC helpers
  lib/obs.sh           ledger, cite, feedback, suggest, health
  lib/access.awk       match reads and citations to note identities
  lib/trace.awk        attribute hits, misses and candidate exposures
  lib/reuse.awk        optional same-call graph-off attribution
  lib/observe.sh       read-only ledger reports
  lib/window.awk       select UTC ledger windows
  lib/report.awk       aggregate text and JSON output
  lib/eval.sh          recall hit@k and paired graph evaluations
  lib/bench.sh         isolated CLI latency measurements
  lib/snip.sh          CLI snippet library (kind: snippet)
install/
  install.sh           installer: --agent <x> | --all | --register-vault | --upgrade
  targets.sh           agent -> {path, adapter, kind} mapping
  lib/catalog.sh       protocol revision and package validation
  lib/protocol.sh      read-only agent instruction checks
  lib/resolve.sh       version comparison and offline tree selection
  lib/release.sh       stable release and tag resolution
  lib/upgrade.sh       backup, install, verify and recover
  adapters/<agent>.md  per agent injection stub templates (.mdc for Cursor)
  adapters/protocol.tsv protocol revision catalog with template digests
  adapters/history/    preserved templates for earlier revisions
templates/
  note.md daily.md moc.md skill.md
VERSION
```

## 4. How the skill works (summary)

The helper `scripts/memovault.sh` reads local Markdown directly through a
single shell runtime. It never probes or launches Obsidian. `MM_FORCE_FS` is
accepted for compatibility and ignored. Both `move` and `rename` stage and
verify edits to supported Wiki and local Markdown links. If a command reports
`recovery required`, pause writers and follow the recovery steps in `SKILL.md`.

### Command inventory

| Purpose | Top-level commands and aliases |
|---|---|
| Help and setup | `help` (`-h`, `--help`), `version` (`--version`), `check-update`, `upgrade`, `preflight`, `doctor` |
| Capture and edit | `new`, `append`, `prepend`, `distill`, `supersede`, `daily`, `daily:append` |
| Retrieve and reuse | `search`, `recall`, `read`, `cite`, `feedback`, `dedupe`, `suggest`, `snip` (`snippet`) |
| Classify and organize | `tags`, `tag` (`by-tag`), `by-heat`, `promote`, `moc`, `move`, `rename` |
| Inspect links | `links`, `backlinks`, `explore`, `orphans`, `unresolved` |
| Observe and evaluate | `health` (`stats`), `misses`, `observe`, `eval`, `bench`, `ledger:rotate` |

### Runtime behavior

`recall` accepts flags before or after the query (`recall --limit 5 "tokens"`);
a missing query is an error so `--limit` cannot be logged as `q=`.

Use `explore <note> --hops 2 --explain` to follow existing links from a
unique entry without writing notes or attribution events. Check each
edge and the final budget summary. Ordinary recall stays at one hop.

Use `--paired` only for an explicitly requested tracked, graph-on recall.
Inspect additional citations with `observe --reuse`. Keep the private
ledger local and omit the flag to stop pairing.

Use `observe --compare previous` for a read-only comparison of adjacent
168-hour ledger windows. Keep the query details from `misses` private.
Use `eval --compare-graph` for paired fixture scores and `bench` for
synthetic latency measurements.

`health` and `stats` scan the vault, summarize ledger activity and record
a health snapshot. Prefer `summary=`, `recall_hit_rate`, token-n hit rates,
`use_rate`, `cite_7d`, `read_7d`, `recall_hit_rate_prev7d`, `delta_*`,
`recapture_new_dup`, `kind_other_pct`, `wide_query_7d`, `moc_count`,
`kind_snippet`, and the
hints `low_recall_hit_rate` / `wide_query` / `low_use` / `capture_after_miss` /
`high_kind_other`.
`cite_rate` and `recapture_dup` remain with their original formulas (deprecated).

`preflight` prints the runtime configuration followed by the skill source.
Use `doctor` to check directory access and search availability offline.

```
runtime=shell mode=fs vault=<path> search=rg|grep forced=0
source=<skill-directory>
```

`runtime=shell` identifies the runtime. The first line retains `mode=fs` and
`forced=0` for older agent stubs.

See `SKILL.md` for the agent facing contract and `docs/ARCHITECTURE.md` for internals.

### Installer and release checks

The following commands run outside the helper. Stable upgrades preserve
agent configuration. Keep protocol changes separate from skill upgrades.

- `./install/install.sh --verify` checks installation structure.
- `./install/install.sh --check-protocol [--source DIR] [--source-spelling DIR] [--agent NAME | --all]`
  compares agent instructions offline. Omit the selector for all targets.
  Only supply an original absolute spelling from a trusted installation
  record. A spelling match still reports `drift` and requires review.
  Every row has `runtime=unverified`. See the [status and exit codes](docs/INSTALL.md#installed-protocol-revisions).
- `./install/install.sh --refresh-protocol --agent codex --dry-run` previews
  one managed block locally. Obtain separate approval before refreshing.
- `./scripts/release.sh check-protocol` validates packaged references
  offline with pending changelog notes. A version bump alone leaves
  revisions unchanged. Register shared body changes for all adapters and
  header changes for the affected target only. Preserve exact history and
  stop on missing assets. See [Maintain protocol revisions](docs/RELEASE.md#maintain-protocol-revisions).

## 5. Working process: SDD-RIPER (mandatory)

Every non trivial change to this repository MUST go through the SDD-RIPER
workflow defined in `docs/RIPER.md`. Summary:

1. **Research** - read the relevant code, docs, and external facts. Do not edit.
2. **Innovate** - compare design alternatives. Record the tradeoffs.
3. **Plan** - produce a concrete spec: files, names, behavior. Get explicit
   user approval before writing.
4. **Execute** - implement exactly the approved plan. Do not expand scope.
5. **Review** - verify the change against the plan, the naming contract, and
   `CHANGELOG.md`.

Rules:
- In Research/Innovate/Plan you may only READ. Ask the user when uncertain; do
  not decide open questions autonomously.
- Do not skip Plan approval. Execution without an approved plan is a violation.
- Respect the naming contract in section 2 and the no-emoji constraint.
- Every change an agent writes in this repository MUST be recorded in
  `CHANGELOG.md` in the same Execute. Put user-facing notes under
  `[Unreleased]` (Added / Changed / Deprecated / Removed / Fixed / Security).
  If the change also bumps `VERSION`, move those notes into `## [x.y.z] -
  YYYY-MM-DD` in that same change. `docs/RIPER.md` is the process record; it
  does not replace the changelog. Review is incomplete if `CHANGELOG.md` was
  not updated.

## 6. Conventions

- Shell scripts use `#!/usr/bin/env bash` with `set -uo pipefail`. Quote all
  variables. Never use `set -e` inside the helper (fallback logic needs explicit
  error handling).
- Markdown files: lowercase filenames, kebab-case. Headings in sentence case.
- All user facing strings and all comments are written in English. The skill may
  contain a Chinese trigger phrase list in `SKILL.md` because users speak Chinese.
- Dates: ISO 8601 (`YYYY-MM-DD`).

## 7. Pointers

- Architecture and data flow: `docs/ARCHITECTURE.md`
- Classification scheme: `docs/CLASSIFICATION.md`
- CLI reference: `docs/CLI-REFERENCE.md`
- Extending the skill: `docs/DEVELOPMENT.md`
- Install guide: `docs/INSTALL.md`
- Process record and spec history: `docs/RIPER.md`
- Vault self-check reports (Chinese; format spec): `docs/health-reports/`
- Release guide and checks: `docs/RELEASE.md` and `scripts/release.sh`
- Release log (mandatory for every agent change): `CHANGELOG.md`
- Approved specs and plans: `docs/superpowers/`
