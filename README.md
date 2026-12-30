# MemoVault

[中文](README_CN.md)

Share a local Markdown knowledge base across coding agents. MemoVault reads
and writes files directly with Bash. Obsidian is an optional browser.
Point each agent at the same directory with `AGENT_MEMO_VAULT`. Run
`./scripts/memovault.sh doctor` from this checkout to check local access
without creating a vault. See [setup and diagnostics](docs/INSTALL.md#local-diagnostics).

| | |
|---|---|
| Skill name | `memovault` |
| Version | `0.12.0` (see `VERSION`) |
| Skill source (after install) | `~/.agents/skills/memovault/` |
| Knowledge vault | `~/.agent-memo-vault/` |
| Vault override | `AGENT_MEMO_VAULT` |
| Heat tiers | `seedling` / `growing` / `evergreen` |
| Optional note kinds | `raw` / `atom` / `scenario` / `persona` / `skill` / `snippet` |

## Why

Coding agents forget across sessions. MemoVault gives them a durable, local
second brain: capture once, link with `[[wikilinks]]`, retrieve by search / tags /
backlinks, and keep promoting notes as they mature.

Agents follow an always-on memory protocol (`recall`, semi-auto capture,
`distill` from inbox/raw into atoms/scenarios, skill SOPs under `brain/skills/`,
and `health` proxy metrics). `daily/` is legacy/human-only; vault `templates/`
are optional.

## Features

- **Capture / edit:** `new`, `append`, `prepend`, `read`, `distill`; `daily` (legacy)
- **Retrieve:** ranked `recall` (token-OR FTS + one-hop graph RRF; skips domain MOCs), filtered `search`,
  `tags` / `by-tag`, `by-heat`, `dedupe`, `related`, `eval`
- Use `observe --compare previous` for a read-only comparison of adjacent
  168-hour windows. See [measurement methods](docs/DEVELOPMENT.md#measuring-recall)
  for paired graph evaluation and isolated CLI benchmarks. Check
  `complete=1`, independent gains, unresolved targets and conflicts.
  An unreadable report can mean a directory lacks traversal permission.
- To check whether a cited result would still appear with the graph off,
  add `--paired` to a traced graph-on recall. Use `observe --reuse` to
  [separate linked additions from full-text reordering](SKILL.md#checking-added-citations).
  A display alone earns no citation. Omit `--paired` to stop. Keep
  `$AGENT_MEMO_VAULT/.memovault/ledger.log` private.
- **Offline development comparison.** Run
  [the same corpus on two local versions](docs/DEVELOPMENT.md#comparing-local-versions)
  with graph expansion off and on. Inspect entry ranks, coverage by direction,
  labeled relevance and hidden-edge controls separately from observed use.
- **Observability:** `cite`, `feedback`, `suggest`, `health`/`stats` (inventory + efficacy: `summary=`, token-n rates, `use_rate`, prev-window / `delta_*`, `low_use`)
- **Graph:** `backlinks`, `links`, `explore`, `orphans`, `unresolved`
- **Organize:** `move`, `rename` (link-safe), `promote`, `supersede`, `moc`
- **Layered memory:** optional `kind` + `status`/`supersedes` + `sources`
- **Single shell runtime:** one bash/filesystem implementation; no headless
  toggle, no GUI probe, no `obsidian` binary required
- **Cross-platform:** macOS and Linux officially; Windows via WSL2 running the
  same bash scripts (no native PowerShell business logic)
- **Multi-agent install:** Claude, Cursor, Codex, Gemini, Cline, Copilot, and more

Vector / semantic search is deferred; see `docs/DEVELOPMENT.md`.

## Requirements

- Bash (macOS ships 3.2; scripts stay compatible)
- `find`, `awk`, `grep`, `mv`, `mktemp`; `rg` recommended (`grep` fallback)
- `jq` only for the optional `--register-vault` step (not required by the helper)

Obsidian is optional: install it only if you want to browse the vault in the
desktop app. The helper never depends on the Obsidian CLI or on the app running.

### Windows

Windows is supported only through WSL2. Install WSL2, then run the same bash
commands from inside the WSL shell (e.g. `wsl ./scripts/memovault.sh ...`). No
native `.ps1` implementation is provided or maintained.

## Quick start

For a **fresh global Codex install** with [skills.sh](https://skills.sh),
[verify the release first](docs/INSTALL.md#3-install) and select just MemoVault at its tag. For an existing installation,
follow [Upgrade](docs/INSTALL.md#8-upgrade) to preserve local settings.

```bash
npx -y skills@1.11.0 add 'askdaddy/MemoVault-SKILL#v0.12.0' --skill memovault -g -a codex -y --no-config --no-telemetry
MM="$HOME/.agents/skills/memovault/scripts/memovault.sh"
"$MM" version
"$MM" preflight
"$MM" check-update
"$MM" upgrade --dry-run
```

The native installer also sets up the vault and agent rules.

```bash
# From a verified checkout. No flags selects all supported agents.
./install/install.sh
./install/install.sh --register-vault   # optional: register vault in Obsidian for browsing
./install/install.sh --verify           # check installation structure
```

Useful variants:

```bash
./install/install.sh --agent cursor
./install/install.sh --upgrade          # latest stable release, keep local settings
```

`--force-fs` is accepted for backward compatibility but is a no-op: the runtime
is always shell, so there is nothing to force. Restart the terminal and your
agent after install. Full guide: `docs/INSTALL.md`.

## Everyday use (agents)

Helper after install:

```bash
MM="$HOME/.agents/skills/memovault/scripts/memovault.sh"

"$MM" preflight
"$MM" new travel "Trip Plan" --kind atom --tags trip --body "See [[City Guide]]"
"$MM" search "Trip Plan" --limit 10
"$MM" backlinks "Trip Plan"
"$MM" rename "Trip Plan" "Trip Plan 2026"   # preserve local links
"$MM" promote "Trip Plan 2026"
```

Use `move` or `rename` for single notes. From `brain/eng/Task.md`,
`[run](../ops/Runbook.md#part)` and `[[Runbook]]` can reach the same file.
When Task moves into `eng/archive/`, the relative path gains another `../`.
The helper preserves single-line local links, skips code, and leaves
reference-style links alone. Manual editor moves bypass this protection.
Pause other writers, resolve conflicts with explicit paths, and follow the
[recovery guide](SKILL.md#recovering-a-failed-move-or-rename) on interruption.

In this repo during development, use `./scripts/memovault.sh` instead.

Canonical agent contract: `SKILL.md`.

### Find a connection before capture

Use `dedupe` to check for an existing account of the same event. Verify
a match and append only if authorized. For distinct knowledge, `related`
suggests unlinked notes. It makes no edits. `suggest` handles promotion
and duplicate review separately.

Try both modes in an isolated practice vault. The first draft has no
support and should print nothing. The second shares a complete identifier.
The example assumes permission to create the two practice notes and
evidence that all 18 records were recovered.

```bash
(
  set -eo pipefail
  practice="$(mktemp -d)"
  trap 'rm -rf "$practice"' EXIT
  export AGENT_MEMO_VAULT="$practice"
  MM=./scripts/memovault.sh
  "$MM" new ops Runbook --body 'Restore all 18 records using REC_317.'
  "$MM" dedupe Drill
  printf '%s\n' --- 'title: Garden' 'domain: ops' 'tags: []' --- 'Plant herbs' |
    "$MM" related --json --draft
  printf '%s\n' --- 'title: Drill' 'domain: lab' 'tags: []' --- 'Replay REC_317' |
    "$MM" related --json --draft --limit 3
  "$MM" read --json brain/ops/Runbook.md
  "$MM" new lab Drill --body '- supports | [[Runbook]] | All 18 records matched after replay.'
  "$MM" backlinks --json --explain Runbook
  "$MM" related --json Drill
)
```

The last command omits the already linked Runbook. In a real capture,
verify the original and recheck the path before linking. If nothing
qualifies, keep an authorized new note standalone. Suggestions grant no
permission. For an older helper whose successful `help` lacks
`related --json`, continue manual linking. Stop using suggestions on
command or parsing errors. See the [capture flow](SKILL.md#7-suggested-capture-flow)
for draft format, reading limits and stale candidates.

### Follow a claim to a counterexample

In the [exploration sample](scripts/e2e/fixtures/exploration), A requires
a live cache (B). C contradicts B. Only A contains the query term. To see
who else wrote about that dependency, run this from the repository root.

```bash
AGENT_MEMO_VAULT="$PWD/scripts/e2e/fixtures/exploration" \
  ./scripts/memovault.sh explore A --hops 2 --explain
```

Look for C with `bridge` set to B's path. The second step goes against
the written link, so its `from` still names C. Read both source passages
before drawing a conclusion. No author asserted a direct link from A to C.

The last JSON line summarizes limits and truncation. An isolated note
returns just this summary. Exploration leaves notes and usage records
untouched. Use ordinary `recall` for one hop or `recall --no-graph` for
text only. See [exploration limits](SKILL.md#graph) and
[the paired experiment](docs/DEVELOPMENT.md#checking-two-hop-paths).

### Which result comes first?

A single full-text match stays first, even next to a hotter note. With
several matches, graph recall protects up to three strong hits, starting
with exact titles or filenames without the extension. If none qualify,
it keeps the first full-text hit. With no match it returns nothing.

For example, only Entrance contains `GatewayTest77`. It links to A, B, C
and D. Reverse links back to Entrance. The default five results are
Entrance, A, B, C and Reverse. The reverse-only slot moves D to sixth.
It uses an existing graph position, so total one-hop coverage can stay
flat. With no reverse-only candidate, D keeps its position.

From the repository root, try the [six-note fixture](scripts/e2e/fixtures/ranking)
in a disposable vault. The last command skips the graph scan and returns
Entrance alone.

```bash
(
  sample=$(mktemp -d) || exit 1
  trap 'rm -rf "$sample"' EXIT
  cp -R scripts/e2e/fixtures/ranking/brain "$sample/" || exit 1
  export AGENT_MEMO_VAULT="$sample"
  ./scripts/memovault.sh recall "GatewayTest77" --limit 10
  ./scripts/memovault.sh recall "GatewayTest77" --no-graph
)
```

See the [ranking rules](docs/ARCHITECTURE.md#one-command-graph-view)
and [isolated comparison](docs/DEVELOPMENT.md#comparing-local-versions).

## Always-on memory protocol

Injected adapters tell agents to:

1. **Recall** at the start of a task (`recall`, fall back to `search`). Flags
   may precede the query. When a hit is used, `read` then `cite`.
2. **Propose then capture** durable knowledge (or write immediately on explicit
   "remember" / "记一下" phrases)
3. **Distill** inbox/raw into `atom` / `scenario` via `distill` (or `sources` +
   `[[raw-title]]`)
4. **Skill SOPs** under `brain/skills/` with `--kind skill`
5. **Health** via `health` when memory looks stale, or the user asks about
   health / efficacy / before-after. Read `summary=` first. Prefer hints
   `low_recall_hit_rate` / `wide_query` / `low_use` / `capture_after_miss` /
   `high_kind_other`.
   `cite_rate` is deprecated. Confirm before any rewrite.

### Check installed agent instructions

Upgrading the skill preserves agent rules. An older block can still pass
`--verify`, which checks installation structure. From a verified copy of
the installed version whose installer lists `--check-protocol` in `--help`,
compare the instructions on disk with the packaged templates offline.

```bash
./install/install.sh --check-protocol --agent codex
./install/install.sh --check-protocol --all
```

Omitting the selector checks all ten targets. Prefer a single target if
you use only one agent. Keep `--check-protocol` in the command because
`--all` alone installs adapters.

- Exit 0 covers `current`, Claude `inline_current` and Pi or Trae `native`.
- Exit 1 means a known older revision (`stale`), an unrecognized change
  (`drift`), a missing injection (`missing`) or damaged markers (`invalid`).
- Exit 2 means unsafe or unreadable input, an unavailable comparison,
  invalid arguments or a problem with the reference files. The highest
  code wins across targets.

Every row says `runtime=unverified`. Confirm actual loading in a fresh
client session. For `stale`, follow the [local preview and rollback
steps](docs/INSTALL.md#refresh-embedded-instructions) before approving a
change. Review `drift` manually to preserve local edits.

If the source directory now has a different spelling, check the installer's
help for `--source-spelling`. With a trusted record of the original path,
you can [check that spelling](docs/INSTALL.md#check-an-original-source-spelling)
without switching installations. A match explains the bytes but still
returns `drift` and exit 1.

### Optional recall tracing (v0.11.0, #3)

Use a fresh, opaque random task ID T and a different attempt A for each
recall. Both parts use ASCII letters, digits, underscores or hyphens. Pass
the same `--trace T.A` and a returned relative path to read or cite.
Omit the option when the origin is unknown. Never reuse example IDs.

```bash
"$MM" recall --trace k72x.1 "travel dates"
"$MM" read "brain/travel/Trip.md" --trace k72x.1
"$MM" cite "brain/travel/Trip.md" --trace k72x.1
```

Cite a useful snippet directly when sufficient. Read only when necessary
(at most three notes per task). Do not create events just to improve rates.
Omitted IDs, ambiguous titles and lost or conflicting evidence leave gaps.
A caller supplying a wrong but consistent ID can still misattribute a use.

In the current rolling 168 hours, let H be recalls returning candidates
and T those with unique, complete evidence. For these T, R counts recalls
with any confirmed read and C counts those with any confirmed citation.
Health and stats show `trace_coverage_rate` (T/H), `read_conversion_rate`
(R/T) and `cite_conversion_rate` (C/T). For H/T/R/C = 5/4/2/2 the rates
are 80/50/50. Percentages round down, with -1 for an empty denominator.
The old `use_rate` still counts citation events over all recalls. These
signals cannot prove quality or explain missing follow-up.

### Miss diagnostics (v0.11.0, #4)

Run `"$MM" misses --limit 5` locally for a sensitive, read-only ranking
(default 10). Only keys with misses appear. A single miss, repeated misses
without hits (persistent) and both outcomes (mixed) are distinct.
A mixed result alone cannot establish a retry. The legacy key merges spaces
and underscores. Exact keys preserve spelling and token boundaries. These
groups stay separate even when displayed text matches.

For an intended follow-up to a miss, give it a fresh ID in the same task
and name the direct parent. For example, if the first two calls miss,

```bash
"$MM" recall "rail dates" --trace k72x.1
"$MM" recall "rail" --trace k72x.2 --after-miss k72x.1
"$MM" search "rail" --trace k72x.3 --after-miss k72x.2
```

Use this pair on an authorized `new` or `append` only when it follows that
miss. Preserve the existing one-retry limit, dedupe and consent rules.
Legacy `capture_after_miss_7d` still uses timing or token overlap.
Keep query details out of shared reports.

## Testing

End-to-end harness (isolated temp vault; never touches `~/.agent-memo-vault`):

```bash
./scripts/e2e/run.sh            # official gate: single shell phase, no Obsidian needed
```

`--fs-only` is kept as a no-op alias for older callers; `--cli-only` is removed.
Agent orchestration skill: `skills/testing-memovault/SKILL.md`
Design: `docs/superpowers/specs/2026-08-04-shell-only-runtime-design.md` (section 8
supersedes the 2026-08-03 dual-mode gate).

## Docs map

| Doc | Purpose |
|---|---|
| `AGENTS.md` | Project charter and naming contract |
| `SKILL.md` | Agent-facing skill definition (source of truth) |
| `CHANGELOG.md` | Human-facing release log |
| [Release guide](docs/RELEASE.md) | Version checks, verification and publishing |
| `docs/INSTALL.md` | Install, verify, upgrade, uninstall |
| `docs/ARCHITECTURE.md` | Single shell layer and data flow |
| `docs/CLASSIFICATION.md` | Domain, heat, and memory kinds |
| `docs/CLI-REFERENCE.md` | Optional Obsidian CLI reference (humans; not a runtime dependency) |
| `docs/DEVELOPMENT.md` | Extending adapters / phases / e2e pointers |
| `docs/RIPER.md` | Spec-driven change log |
| `docs/health-reports/` | Dated vault self-check reports (`README.md` is the format spec) |

## Hard constraints

- No emoji in files, comments, docs, scripts, or note content
- Never write outside `$AGENT_MEMO_VAULT`
- Confirm with the user before delete or bulk move

## License

[MIT](LICENSE) — Copyright (c) 2026 Seven Chan
