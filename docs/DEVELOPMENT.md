# Development guide

How to extend MemoVault: add a target agent, add a subcommand, or build a later
phase (vector search).

## 1. Working process

Every non trivial change follows SDD-RIPER (see `RIPER.md`):
Research -> Innovate -> Plan -> Execute -> Review. Do not execute without an
approved plan. Respect the naming contract in `AGENTS.md` section 2 and the
no-emoji rule.

## 2. Repository layout recap

- `SKILL.md` is the single source of truth for the agent contract. Installed
  copies are pointer stubs.
- `scripts/memovault.sh` dispatches; `scripts/lib/fs.sh`, `rewrite.sh`,
  `classify.sh`, `obs.sh`, `eval.sh`, and `snip.sh` implement behavior.
- `install/install.sh` + `install/targets.sh` + `install/lib/resolve.sh` +
  `install/adapters/*.md` handle per agent installation and upgrade.
- `templates/` are optional Obsidian Templates files for humans; they are not
  the agent write source.
- `docs/` are specs for humans and deeper agent context. Approved change specs
  live under `docs/superpowers/`.

## 3. Adding a subcommand

1. Add the dispatch branch in `scripts/memovault.sh` (`main()` `case`).
2. Implement vault I/O in `scripts/lib/fs.sh`. Wikilink rewriting goes in
   `scripts/lib/rewrite.sh`. Ledger / health / suggest go in `lib/obs.sh`.
   Recall fixture eval goes in `lib/eval.sh`. CLI snippets go in `lib/snip.sh`.
3. If it touches classification, add a helper in `scripts/lib/classify.sh`.
4. Document it in `SKILL.md` (Commands) and the mapping table in
   `docs/ARCHITECTURE.md` (section 5).
5. Keep writes under `$MM_VAULT`: `mmfs_locate` / `mmfs_note_path` resolve
   inside the vault; `mmfs_has_dotdot` rejects `..` traversal.

Conventions:
- `set -uo pipefail`. Quote variables. Never `set -e` inside the helper.
- Print machine readable results to stdout; print diagnostics to stderr.
- Return non zero on hard failure; degrade gracefully where possible.
- Bash 3.2 compatible (the shebang is `#!/usr/bin/env bash`; macOS still ships
  3.2). Avoid: associative arrays, `${v,,}`, `mapfile`/`readarray`, and `case`
  patterns that put a `[...]` glob class immediately before a space (it fails to
  parse in 3.2). Quote literal text inside patterns, e.g. `*"not found"*`.
- Cross-platform: never use `sed -i` (GNU/BSD disagree). Write to a `mktemp` file
  then `mv`. Use only `/` paths and `$HOME` / `$TMPDIR`. The same scripts run on
  macOS, Linux, and Windows via WSL2; do not add platform-specific branches.

## 4. Adding a target agent

1. Determine the agent's rules/skill location (personal/global path) and the file
   format it expects (SKILL.md with frontmatter, an `AGENTS.md`/`GEMINI.md`
   append block, a `.mdc`/rules file, etc.).
2. Add an entry to `install/targets.sh`:
   ```bash
   mm_target_<agent>='path|adapter|kind'
   ```
   where `kind` is `skill` (drop a SKILL.md), `rules` (drop a rules file), or
   `agents` (append a block to an AGENTS.md style file).
3. Write `install/adapters/<agent>.md` using placeholders:
   - `__MEMOVAULT_SOURCE__`  -> skill source dir
   - `__MEMOVAULT_VAULT__`   -> vault path
   - `__MEMOVAULT_HELPER__`  -> helper script path
4. Test with `./install/install.sh --agent <agent> --dry-run`.
5. Document in `docs/INSTALL.md`.

Adapters default to a pointer stub (small file that tells the agent where the
canonical `SKILL.md` lives). Pass `--inline` to `install.sh` to embed the full
`SKILL.md` instead, for agents that do not follow cross-file references.

## 5. Phase 2: vector / semantic search (reserved, not built)

Goal: add `search:vector "<query>"` that returns semantically similar notes.

Note: optional frontmatter `kind` / `sources` (layered memory protocol) are
orthogonal to this phase. Vector search may later weight by `heat` / `kind`, but
kinds work with full-text `search` alone.

Reserved seam:
- A new `scripts/lib/vec.sh` behind the same dispatcher in `memovault.sh`.
- An index stored under `$AGENT_MEMO_VAULT/.memovault/vec/` (gitignored concept;
  never mixed into `brain/`).
- A reindex trigger after `new`/`append`/`move`/`rename`.

Candidate stack (decide at Plan time, not now):
- Embeddings: a local model (e.g. via `ollama`) or an API.
- Store: `sqlite-vec`, `lancedb`, or a plain `.jsonl` + cosine in awk/node.
- This layer is fs/index only and never depends on the Obsidian app running.

Constraints to honor when built:
- No network requirement at query time if a local model is used; or clearly mark
  an API dependency and gate behind a setting.
- Keep full text `search`, `tags`, and `backlinks` as the always-available path.
- Respect the no-emoji and never-write-outside-vault rules.

## 6. Testing

End-to-end acceptance (official gate: single shell phase; Obsidian not required):

1. Design: `docs/superpowers/specs/2026-08-04-shell-only-runtime-design.md`
   (section 8 supersedes the 2026-08-03 dual-mode gate; the older spec is
   historical).
2. Mechanical entry: `./scripts/e2e/run.sh` (`--keep` for protocol follow-up;
   `--fs-only` is a compat no-op; `--cli-only` is removed).
3. Agent orchestration: `skills/testing-memovault/SKILL.md`

Quick syntax check:

```bash
bash -n scripts/memovault.sh scripts/lib/*.sh install/install.sh
```

Do not run e2e against the production vault `~/.agent-memo-vault`; the harness
uses an isolated temp directory.

## 7. Versioning

- `VERSION` holds `MAJOR.MINOR.PATCH`.
- Breaking changes to the agent contract (subcommand names, frontmatter shape)
  bump MINOR at minimum and are recorded in `docs/RIPER.md`.
- Every agent change in this repository updates `CHANGELOG.md` in the same
  Execute (see `AGENTS.md` section 5). Use `[Unreleased]` unless `VERSION`
  also bumps, in which case add `## [x.y.z] - YYYY-MM-DD`. RIPER stays the
  process record; it does not replace the changelog.

Use `scripts/release.sh sync` after editing `VERSION`. Check the release
section and metadata with `scripts/release.sh check`. The [release
guide](RELEASE.md) covers verification, publication and recovery.

## Extending relation v1

Source `scripts/lib/relations.sh` with the normal path guards and consult
[the record contract](ARCHITECTURE.md#internal-relation-records-v1).
Validate the version with `mm_check_relations` before use. Reject unknown
major versions before writing. Consumers must work with the first eleven
fields alone and ignore trailing fields, reserved for optional source ID,
target ID, relation type and provenance in v0.13.0. Paths identify files
within one scan only. Never infer persistent IDs or populate frontmatter
from the catalog. Keep the byte-span and distribution tests in suites 18
and 09 when adding a runtime component.

## Testing relocation

Build a separate expected tree directly from fixed text. Compare it with
the entire resulting note tree after each operation, including line
endings and final newlines. Check blockquote fences, stray brackets and
frontmatter delimiters with whitespace. A second scan alone shares the
same parsing assumptions as the first.

Use `scripts/e2e/suites/20-relocate.sh` in the isolated harness. One simulated
agent captures a target and referencing note. Another recalls and traces
it before and after the first changes the target and moves the source.
Check the exact source bytes as well as graph equivalence. Test preparation,
concurrent edits, partial installation, blocked rollback and interruption
with disposable PATH wrappers. Never use a live vault for fault injection.
Keep link parsing in `relations.awk` and rendering in `rewrite.awk`.
See [recovery instructions](../SKILL.md#recovering-a-failed-move-or-rename).

## Measuring recall

Run reports against the intended local ledger only. For repeatable examples
use an isolated HOME and a temporary `AGENT_MEMO_VAULT`. A configured
`env.sh` can override the vault for normal commands. Confirm with preflight.
The benchmark ignores that file and stages its own runtime without it.

```bash
MM=./scripts/memovault.sh
"$MM" observe --compare previous --group-by agent --json
"$MM" observe --group-by origin
"$MM" eval --limit 5
"$MM" eval --no-graph --limit 5
"$MM" eval --compare-graph --limit 5
for size in 100 500 1000; do
  "$MM" bench --size "$size" || break
done
```

The first two commands inspect recorded usage. Verify coverage, visible
extent and both denominators before discussing changes. Do not start
collection or publish sensitive ledger rows. Historical health snapshots
are separate. For the adjacent-window contract see the
[architecture](ARCHITECTURE.md#read-only-observation).

The remaining commands use synthetic inputs. Compare both modes with the
same cases and limit. Paired output gives each ID and the two hit/rank
pairs. Rank zero means no positive match within the limit. Top 1 and Top 5
retain their own scoring depths. Compare gains, losses, changes among
shared hits, misses on both sides and negative-case false returns. Inspect
`distinct_gained` as well as `gained`. Equal queries with the same uniquely
resolved target path count once. Ambiguous targets stay unresolved. In the
20-case fixture c2 and graph1 both gain rank 2 for one distinct scenario.
Extra cross-domain, rank-loss and false-return tests have a separate
denominator in `scripts/e2e/suites/23-paired.sh`.

To reproduce the large match case, create a single Many.md in an isolated
fixture with 20,000 lines containing Token. Use one positive row for Token
expecting Many. With grep, both modes must return rank 1. For the order
check, link a matching hub to Target.md with title Actual Title and alias
Alias. Pair an alias expectation with a path expectation, then reverse
the rows. Both orders give one unresolved case and one independent gain.
With a nonprivileged account, remove traversal from the fixture root and
then its metadata directory separately. Both must report unreadable.
Restore permissions before disposing of each fixture.

Require all paired IDs and `complete=1`. Exit 0 alone is insufficient on a
helper that ignores the option. The graph-on positive gate remains 80%.
Exit 1 means the graph-on side missed that gate with complete results.
Exit 2 signals invalid options, unusable cases or execution failure.
`--compare-graph` conflicts with `--no-graph`. Use `--fixture DIR` for
another fixture with `brain/` and a three-column `cases.tsv`.

Bench creates a temporary directed ring. For each seed count (zero or one)
and graph mode it warms up once and times 20 new helper processes at limit
5, alternating mode order. The wall clock includes startup, relation
preparation when enabled, ranking and normal CLI output. It excludes
fixture creation, validation and reporting. Each row names platform,
backend, size, scenario, graph, warmups, successful samples and failures.
P50 and P95 are the nearest ranks ceil(p times N) of sorted milliseconds.
Times are unavailable if warmup, timing or the required sample count fails.
Never substitute zero for a failure. Compare timings only under equivalent
local conditions. No cross-platform speed threshold is implied.
