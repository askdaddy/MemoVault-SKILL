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

## Comparing local versions

Use Bash 3.2 or later, awk, standard shell tools, Git, a SHA-256 utility
(`shasum` or `sha256sum`) and either rg or grep. The development script
runs locally from this repository. It does not install either checkout.
Start in a clean candidate checkout without `env.sh`. Choose a trusted
baseline commit. The example uses the 0.12.0 measurement revision.

```bash
(
  set -eo pipefail
  scratch=$(mktemp -d /tmp/mv-pair.XXXXXXXX)
  trap 'rm -rf "$scratch"' EXIT
  mkdir "$scratch/base"
  git archive 1dfcfa1ed178411d9b0dab2fe08cf114ee88a785 |
    tar -xf - -C "$scratch/base"
  export AGENT_MEMO_VAULT="$scratch/caller"
  mkdir "$AGENT_MEMO_VAULT"
  ./scripts/memovault.sh eval --compare-graph --limit 5
  ./scripts/e2e/compare.sh "$scratch/base" . > "$scratch/report"
  grep -E '^(format|side|corpus|nodes|queries|coverage|ranking|discovery|drafts|capability|complete)=' "$scratch/report"
  # Optional, run on an idle machine.
  # for n in 100 500 1000; do
  #   ./scripts/e2e/compare.sh "$scratch/base" . --bench "$n"
  # done
)
```

For two existing Git trees supply their roots as the first and second
arguments. A Git tree reports its HEAD plus the actual staged runtime
digest. An archive reports `head=unknown`. Keep the source commit with
your results. Compare only matching corpus digests and measurement rules.
The private 102-entry snapshot is not distributed. The driver reports
`historical_snapshot=unavailable` because it verifies the supplied pair
only. Establish historical identity separately from the original manifest.
This example uses a synthetic corpus. Measure natural usage separately.

To reproduce the #42 direction experiment, start at its candidate revision.
Use the same scratch directory and caller setup as above, with
`100e947a7d9e5e92ac1abc0f2c672f068aa4d443` as the base. Inside the subshell
run the following on disposable copies. A zero quota isolates protection
and candidate ordering. Only the development copies vary the quota.

```bash
for slots in 0 1 2; do
  tree="$scratch/slot-$slots"
  mkdir "$tree"
  git archive HEAD | tar -xf - -C "$tree"
  file="$tree/scripts/lib/fs.sh"
  test "$(grep -c '^  local reverse_slots=1$' "$file")" = 1
  sed "s/^  local reverse_slots=1$/  local reverse_slots=$slots/" "$file" > "$file.tmp"
  mv "$file.tmp" "$file"
  ./scripts/e2e/compare.sh "$scratch/base" "$tree" \
    --fixture "$PWD/scripts/e2e/fixtures/ranking" > "$scratch/slot-$slots.txt"
  grep -E '^(coverage=candidate-on k=5 |complete=)' "$scratch/slot-$slots.txt"
done
```

Repeat with the same approved snapshot or omit `--fixture` for the
independent four-node judgments. The six-note graph has just one
reverse-only path from Entrance, so quotas one and two coincide there.
Inspect the direction, cross-domain and relevance changes separately.

### Reading the comparison

The older 20-case command still counts c2 and graph1 as one independent
gain. The separate four-node example has A and B referencing each other,
C pointing to B and isolated D. At 0.12.0 the graph covers 3/3 forward and
1/1 reverse-only neighbors by rank five. Only two entries remain first.
The labeled queries have three independent positives and two negatives.
One duplicated positive and one ambiguous title are excluded. At five,
graph-off hits 1/3 and graph-on hits 3/3, with 1/2 false returns in both.
Inspect `case=q1`, its `judgment` and `change` records to see which target
entered. Compare base-on to candidate-on for algorithm changes.

The first line identifies `mv-comparison-v1`. Each line consists of
space-separated key=value fields. Case IDs n1, n2, ... use byte-sorted
eligible paths. IDs q1, q2, ... and draft IDs follow their input order.
Keep reports local. Public summaries should omit per-case data.

| Field | Interpretation |
|---|---|
| `order`, `rank` | Ordered canonical IDs up to 100, and entry position within K. A missing position is 0. |
| `one`, `cross`, `two` | Directed one-hop targets, their cross-domain subset, and ordered pairs at undirected distance exactly two. |
| `hit`, `mrr` | Fraction with any accepted target by K, and mean reciprocal rank of the first such target over the same positives. Misses contribute zero. |
| `false_returns` | Negative queries with any result divided by eligible negatives. Empty denominators are unavailable. |
| `worst`, `best` | Hits when the hidden target is last or first among tied scores. Both directions of a pair are hidden together. |
| `precision3`, `displayed_precision` | Correct suggestions in the first three divided by three seats per draft or by actual displayed seats. The example gives 1/6 and 1/3. |

The discovery and draft rows are offline controls. A capability marked
`unavailable` has no product score. See the
[measurement contract](ARCHITECTURE.md#offline-comparison) for details.

### Supplying a separate fixture

Add `--fixture DIR` to replace the bundled
[connection sample](../scripts/e2e/fixtures/connection). Use a private,
disposable snapshot outside both runtimes and the caller vault, never a live
vault. Include only regular files, no symlinks, hard links or ledger.
Place Markdown in `brain/<domain>/` and optionally `daily/`. Avoid hidden
files (including macOS resource forks), commas, control characters and
` title=` in note paths. Use LF-terminated TSV files without headers.

- Each `queries.tsv` row has query text, accepted targets, optional
  supplements and distractors. Use comma-separated exact relative paths
  or unambiguous display titles. Use a dash for an empty list. A dash in
  the accepted column labels a no-answer query. Neither supplements nor
  distractors earn hits.
- Each `expect.tsv` row starts with a group. For `explain` supply source,
  target, relation and reason. For `path` supply start, intermediate and
  end. For `draft` supply an unpublished title, domain, comma-separated
  tags and one accepted path or a dash. The draft control sees only tags.
  Both TSV files can be empty for structural checks alone.

### Checking explanation coverage

Inside the comparison example above, after creating the baseline, use a
separate copy of the seven-type fixture. To compare with the last ranking
change, use commit `759a88b` for the baseline archive.

```bash
cp -R scripts/e2e/fixtures/reasons "$scratch/reasons"
./scripts/e2e/compare.sh "$scratch/base" . --fixture "$scratch/reasons" > "$scratch/reasons.out"
grep -E '^(capability=explain|complete=)' "$scratch/reasons.out"
```

Each arm reports support separately. Older scans are unavailable. Inspect
`evidence` rows by anonymous edge and target offset and `conflict` rows
by ordered pair. The denominator is the same set of eligible directed
edges. Multiple occurrences count once per metric. For the historical
lexical check remove Wiki links, whitespace and punctuation. Keep the
strongest context per edge: `bare` for no text, `generic` for a generic
association label, `extra` for everything else. Even formatting left
by a Markdown link can contribute extra text.

`typed` counts recognized relations and `stated` counts nonempty reasons.
`candidates` further excludes punctuation and generic labels such as
"related" and "see also". None of these measures establishes correctness.
An `explain` expectation uses a dash for a missing reason. `matched`
requires the exact author direction, relation and reason. Optionally add
a sixth column, `correct` or `incorrect`, only after a human checks the
claim against the source. `reviewed` counts matched, judged cases over
all expectations. `correct` uses the reviewed cases as its denominator
and is unavailable without judgments. Keep private examples local.

### Checking two-hop paths

Use the scratch directory and isolated caller from the comparison example.
For the pre-exploration baseline, archive the merged #44 commit `7dc674d`
into the empty base directory. The
[ten-note fixture](../scripts/e2e/fixtures/exploration) includes two disjoint
components. One has A pointing to B, C pointing to B and D pointing to A.
The other has competing targets for the last replaceable position.

```bash
cp -R scripts/e2e/fixtures/exploration "$scratch/paths"
./scripts/e2e/compare.sh "$scratch/base" . --explore "$scratch/paths" > "$scratch/paths.out"
grep -E '^(exploration|unchanged|insertion|ranking|impact|stratum|complete)=' "$scratch/paths.out"
./scripts/e2e/compare.sh "$scratch/base" . --bench-explore 100
```

Check `unchanged` for exact agreement of both ordinary recall modes across
the two runtimes, including entry probes. Read three results separately.

1. **Paths.** Before adding probes, run the public explorer on each eligible
   note. A separate verifier checks both endpoints, the traversal and author
   directions, byte ranges, source lines or redaction, shortest distance and
   summary counts against a separate scan. Missing or invalid records abort
   scoring. A version without the command is marked unavailable. At each K,
   `exploration` counts ordered targets by shortest distance, plus verified
   edges and complete paths among the first K displayed paths. A displayed
   two-hop path contributes two edges. `expected_paths` checks the exact
   primary bridge in each `path` row. `truncated` counts entries that hit a
   traversal budget, independent of K. Gains and losses compare with that
   runtime's default single-keyword probe. Allow for the probe's seed
   consuming a position that explicit exploration leaves for a neighbor.
2. **Query experiment.** Compare `candidate-off`, `candidate-on` and
   `candidate-trial` on the same labeled queries. The trial uses the first
   five full-text hits in graph-on order, identified against the complete
   graph-off set. It interleaves verified paths across seeds, admitting up
   to 50 distinct neighbors, five non-leaf bridges and 20 new two-hop
   targets. A direct match or a neighbor of any seed is ineligible as a
   two-hop target. The first candidate fills a vacancy or replaces the last
   outgoing graph seat among the first five. Direct and reverse-only seats
   stay put. With no eligible seat the list stays unchanged. A displaced
   item moves to sixth. Remaining candidates append only after five occupied
   positions. Public recall keeps its ordinary one-hop behavior.
3. **Judgments.** `ranking` uses query-level hits and negative false returns.
   `impact` counts gained and lost accepted targets, direct matches leaving K
   and distractors displacing accepted results. Unjudged replacements are
   separate. For cases with an insertion, `stratum` groups changes in accepted
   target counts by single or multiple text matches, bridge degree and
   observed route count. These groups overlap. In the sample q1 gains C via B.
   At five, q2 benefits from inserting U and q3 loses the accepted S to
   the same U. Such labels cannot establish actual citation or answer quality.

To check failure behavior, edit only the disposable copy. Delete the line
linking A to B in `brain/lab/A.md` and repeat the comparison. The stale
`path` expectation must fail. Remove just that expectation, retain q1 and
repeat. C must no longer appear in q1. Keep the changed corpus digest
separate from the original run.

`--bench-explore` uses the same sizes and percentile rules as `--bench`.
It alternates the two versions on a ring, an eight-edge ring and a ring
with a high-degree bridge. Each shape uses a single seed for graph-off
and graph-on recall at five, plus a separate explicit exploration of
Node0. Record absolute exploration times for supported versions only.

### Detecting incomplete comparisons

Require exit 0 and the final `complete=1 failures=0` for a quality report.
A nested replay may return 1 with all IDs present when its graph-on score
misses the original threshold. That comparison remains valid. Missing
rows, broken searches, mismatched runtime identity, overlapping roots or
a helper ignoring the graph switch stop the driver with exit 2 and no
score table. For example, passing `.` as both roots reports `reason=overlap`.
Check the named side, its VERSION, helper, libraries and permissions.
Use independent clean copies to retry. Do not bypass a failed guard.

For latency, `--bench SIZE` replaces quality evaluation. It compares
one-edge and eight-edge forward rings of the same size, with zero and one
keyword seed, both graph modes and alternating version order. Each cell
has one warmup and 20 attempts at limit five. Require 20 successful calls
and a successful warmup. Report failures alongside timings. A failed
cell returns unavailable percentiles and makes the run nonzero. The
10th and 19th sorted samples give P50 and P95 in milliseconds. Use the
same PATH, machine and load for comparisons. To check the fallback, use
a PATH with grep and the required tools but no rg, then verify the
reported backend.

### Evaluating capture suggestions

Use the same clean checkouts and scratch directory as the local comparison
above. Set the baseline archive to the merged #43 commit `299af18`.
Copy the synthetic task directory outside the checkouts before running.

```bash
cp -R scripts/e2e/fixtures/association/check "$scratch/check"
./scripts/e2e/compare.sh "$scratch/base" . --related "$scratch/check"
./scripts/e2e/compare.sh "$scratch/base" . --bench-related 100
```

The optional `trials.tsv` has eight tab-separated columns without a
header. Supply a unique case ID, group (`note`, `draft`, `disputed`),
canonical source path or draft title, domain, comma-separated tags,
summary, comma-separated acceptable paths and reason label. Use a dash for
empty fields. Keep the source of a draft out of the vault. Use the separate
`tune` directory to select a policy. Freeze the check subjects and answers
before testing. Labels are consumed only by the evaluator. Keep private
fixtures local. The command reports generated IDs. Preserve the input
digest privately with the tested revisions.

- `historical_discovery` reproduces the original inline-tag control.
  `discovery` removes tags revealing an identity. Compare like for like.
  A signal on a currently unlinked pair is not a known missing link.
- `--related` stages both runtimes and requires identical graphs.
  A missing command has no product score. Each hidden trial subtracts
  a single pair from both neighbor sets and candidate exclusions without
  mutating shared data. Hold out every occurrence in either direction.
  Exclude title and alias features as well as lines with links or direct
  identity references from this exercise. Use the labeled cases to test
  the full signal set. Report stable path order, worst and best positions
  under ties, cross-domain hits, empty lists and individual gains/losses.
- `simple` uses tags and neighbors with the same qualification rules.
  `all` uses the [full scorer](ARCHITECTURE.md#related-notes-at-capture-time).
  Single-component trials keep the qualification rules. Count distinct
  acceptable paths in the first three. Divide by three seats per input for
  `fixed3`, or by occupied seats for `displayed`. Count refusals over all
  inputs and false returns over no-answer cases. `cross_errors` counts
  cross-domain errors over all errors. Empty denominators are unavailable.
  Disputed cases and the legacy connection example have separate totals.
- `--bench-related` runs note and stdin modes on 100, 500 or 1000 synthetic
  ring nodes, one warmup and 20 fresh processes per mode. Both must find
  the planted identifier. The existing P50/P95 and failure rules apply.
  These timings measure a synthetic workload. They say nothing about
  real adoption, and unsupported versions have no timing baseline.

### Checking additional citations

Use the [local comparison setup](#comparing-local-versions) with the
merged #45 commit `9647e2d` in the `git archive` command. Inside that subshell run the
following commands against the [synthetic example](../scripts/e2e/fixtures/reuse).
Keep the fixture copy outside both checkouts and the caller vault.

```bash
cp -R scripts/e2e/fixtures/reuse "$scratch/reuse"
./scripts/e2e/compare.sh "$scratch/base" . --reuse "$scratch/reuse"
./scripts/e2e/compare.sh "$scratch/base" . --bench-reuse 100
```

The driver compares ordinary graph-on and independent `--no-graph`
output byte for byte across the two checkouts. It then checks that the
candidate's paired display matches ordinary graph-on, including the full
ordered path vector in its single traced event. It checks every displayed
path's graph-off rank, both byte counts including newlines and the complete
independent graph-off list. A displaced path has no slot in the event.
The frozen graph-off list supplies its identity for calibration only.

Use only approved, disposable offline inputs with the same restrictions
as [other fixtures](#supplying-a-separate-fixture). This mode needs just
`brain/` and two headerless TSV files. Keep the original revision, backend
and input manifest privately. The release number alone cannot identify
the scoring policy.

- `reuse.tsv` gives a unique ASCII case ID, exact query with single spaces
  between tokens, positive K and ordered graph-off paths. Separate paths
  with commas and use `-` for an empty display.
- `history.tsv` gives one historical attempt per row with case ID, query,
  K, policy, original `brain/` fingerprint and ordered graph-on paths.
  Keep unknown K missing. A dash for the fingerprint means unverified.
  Never substitute a digest computed at replay time for a missing original.

Expect four calibrations and twelve synthetic historical attempts.
Four match the original snapshot and one reproduces the order with
unverified provenance (`diagnostic`). Exclude one missing key, three
query/K/policy mismatches, two list differences and one snapshot mismatch.
The list differences include A,D,B in place of A,B,D. Matching membership
alone would admit that row. Keep both replay groups apart from same-call
observations. No historical row is imported into the staged ledger.

Only the exact bundled note fingerprint enables the citation exercise.
Each group starts with a fresh local ledger. Compare the two outcomes.

| Synthetic group | Ordinary baseline | Paired candidate |
|---|---|---|
| A links to B, D links to A | Nine positions across three attempts. Read D, cite B twice on one attempt and A once on another. Three events reach two distinct positions. | B is absent from graph-off. A stays first. One of two cited positions is additional and comes from a link. |
| Six matching notes without edges | Both lists have five positions. Cite the oldest exact filename match once. | Protection moves that full-text match to first and displaces one newer file. One of one cited positions is additional. Zero come from links. |

For a mixed ledger, run ordinary and paired recalls with distinct traces
in the same disposable vault. Check `observe --reuse --json` for separate
cohorts and unpaired calls. Drop `--paired` and use ordinary `observe`
to return to the default workflow. Leave prior rows in place.

`--bench-reuse` uses a single seeded ring at K=5 and the same text output
and trace length in both modes. It resets the synthetic ledger before
each timing and compares each row's bytes including the newline to the
ordinary row on that checkout. Use the [timing and failure rules](#detecting-incomplete-comparisons)
above. Record unsupported versions and untested platforms separately.

#### Reviewing answer evidence independently

Freeze the sampling window and selection rule first. Review both additional
citations in this small exercise. Give two reviewers the task, original
answer if available and cited passage. Withhold ranks, origins and mode
until both record a judgment. Classify each claim as supported and useful,
irrelevant, incorrect or impossible to judge. Record the number sampled,
missing answers or sources, disagreements and their resolution. Share
only aggregate counts.

- For “When should the sample be read?”, the answer “Read the sample
  after ten minutes.” agrees with B and directly answers the question.
- For “What does Signal46 mark?”, the source exists but the answer is
  missing. Classify it as impossible to judge.

A useful citation alone cannot establish improvement over an alternative
answer. Assess real traffic separately with explicit authorization,
identifiable policies, a sufficient observation window and sample and
coverage thresholds agreed in advance. Without those conditions, report
insufficient evidence and leave natural benefit unverified.

### Preparing an offline value review

From the repository root, use a fresh Bash session and a disposable
directory outside both checkouts. Keep the exposure table and key private.
Do not send raw notes, the key or the source directory to judges. Run the
examples in this section in the same session.

```bash
set -eo pipefail
umask 077
scratch=$(mktemp -d /tmp/mv-review.XXXXXXXX)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch"/{base,caller}
export AGENT_MEMO_VAULT="$scratch/caller"
git archive a6487fe6cecab871f8af34370a7effca124f775b | tar -xf - -C "$scratch/base"
cp -R scripts/e2e/fixtures/value/live "$scratch/live"
mkdir "$scratch/packet"
cp "$scratch/live/"{tasks,extracts}.tsv "$scratch/packet/"
./scripts/e2e/compare.sh "$scratch/base" . --value-tags "$scratch/live" \
  > "$scratch/packet/frames.tsv"
./scripts/e2e/value.sh blind "$scratch/packet" 73191 > "$scratch/blind.tsv"
./scripts/e2e/value.sh key "$scratch/packet" 73191 > "$scratch/private.tsv"
```

Use `--value` for two full scorers or `--value-tags` to restrict A to tags
for related notes. Both use graph-on recall for the query cases. The
driver checks the same graph, fixture and eligibility before exporting
the first three positions. Missing related support gives an unavailable
diagnostic and no score. A failed comparison exits 2. Existing comparison
modes keep their previous output. Run each export outside the fixture.

#### Private inputs and handoff

Use UTF-8 TSV without headers, CRs, control characters or embedded tabs.
The local driver also uses the standard `iconv` utility to check encoding.
IDs start with an ASCII letter and contain up to 80 letters, digits,
underscores or hyphens. The three files below form one immutable packet.
Freeze the cases, family split, rubric and seed before reviewing.

| File | Fields in order |
|---|---|
| `frames.tsv` | One `arm` row per method with A/B, HEAD or `unknown`, runtime SHA-256, corpus SHA-256, graph SHA-256, eligibility policy ID, exclusion policy ID, depth 3 and method ID |
| Same file | One `show` row per arm and trial with A/B, trial ID, kind, source ID and ordered target IDs separated by commas. Use `-` for no results |
| `tasks.tsv` | Trial ID, intent family, `tune` or `holdout`, intent ID, comma-separated slices, curated question and source context |
| `extracts.tsv` | One target ID and curated excerpt per candidate |

The export uses `n` plus the one-based index in the sorted eligible file
list. `h3-4` hides the pair from note 3 to note 4. `t1` refers to the first
`trials.tsv` row. Drafts and queries use synthetic sources `d1` and `r1`.
Identical draft inputs or repeated query strings keep the first source ID.
The first `queries.tsv` row gives recall trial `q1`. Supply pre-cleaned
drafts with the source removed. Keep links, identities and direct answers
out of the scoring text in a leave-one-out experiment. Hidden trials use
the existing feature mask. Use a fresh export and separate packet after
any input change. Do not edit ranks to match a previous key.

A frozen exposure table can also come from an isolated earlier run.
Keep both receipts and the original positions. The evaluator can check
matching metadata and IDs, not authenticate a hand-made table. Do not
reconstruct one from a histogram. Attach the same canonical source ID
to repeated exposures. The review unit is intent, source and target.
Reversing direction creates another unit. Only the first three distinct
positions of each arm are in scope. Duplicate targets in a row are invalid.

- Use trial kinds `draft`, `note`, `hidden` or `recall`. Tag slices as
  `cross`, `local`, `isolated`, `noanswer`, `homonym` or `opposite`.
  Slices can overlap. Assign paraphrases to one family before tuning.
  Duplicate prompts and intent IDs cannot cross families. Human review
  must still identify semantic paraphrases.
- Prepare only enough neutral text to judge the question. Inspect each
  rendered row for names, traceable phrases, link hints and leaked answers.
  The format filter catches common mechanical cues only. Never hand out
  the private inputs, seed, key, scores, old links, alternate versions or
  method names. Keep sensitive material local. Use an unshared seed from
  1 to 999999999. The example seed and ratings are public test data.
- Give the same anonymous packet to two independent readers. The five
  fields are batch, item, question, context and excerpt. For `link` ask
  whether the source should point to this item. For `help` ask whether
  the item would change or improve the current decision. Do not infer
  either from the other. The private key matches batch and item to the
  intent, source, target and split. Withhold it until judgments are in.

#### Recording and resolving judgments

Each person returns a separate file. Each row contains batch, item, axis
(`link` or `help`), distinct reviewer ID, grade, integer seconds or `-`,
and a short rationale. Use the same reviewer ID throughout each file.
Keep both original files immutable. Count `high` (changes the decision)
and `useful` (adds usable evidence) as effective. Use `weak` for a topical
connection alone, `irrelevant` for no connection, `misleading` for a harmful
inference and `unknown` for insufficient evidence.

For disagreements a third person may return a row in the same format.
An empty file means no decisions. Missing votes, unresolved disagreements
and final `unknown` stay pending. Agreement measures exact grades before
adjudication among items with both votes. The batch binds the input
digests, seed and rubric version. Invalid rows, duplicate votes, reused
reviewer IDs, stale batches and unsolicited overrides stop scoring with
exit 2 and no partial report. Reordering vote rows is harmless.

```bash
v=scripts/e2e/value.sh
for name in calibration layers; do
  pack="scripts/e2e/fixtures/value/$name"
  "$v" blind "$pack" 73191
  "$v" key "$pack" 73191
  "$v" score "$pack" 73191 "$pack"/{first,second,arbiter}.tsv \
    > "$scratch/$name.report" || exit 1
  grep -E '^(review=|decision=|delta=link slice=holdout |complete=)' \
    "$scratch/$name.report"
done
```

Use only the aggregate rows for sharing. Keep even anonymous `change`
rows and the batch fingerprint local for private runs. To withdraw, stop
distributing and scoring the packet. Exclude withdrawn votes and rerun
with a fresh packet if inputs changed. No product switch, installation,
ledger backfill or note migration is involved.

#### Reading the paired report

Each `axis` has separate trial counts, exposure totals, fractions and
changes. `hit` counts trials with any confirmed effective result. A refusal
is a trial with no display under that budget. These fractions use all
trials in the slice, including no-answer cases. An empty denominator is
unavailable. A pending item contributes to the upper bound only.

| Budget | Positions kept for each trial | Denominator of `useful` and `upper` |
|---|---|---|
| `fixed` | First three, with vacancies | Three times the number of trials |
| `equal` | The shorter of the two lists, capped at three | Sum of those common lengths |
| `natural` | Each arm's own first three | Positions actually displayed |

`known`, `misleading` and its upper bound always use displayed positions.
`directions` counts distinct effective ordered endpoints. `pairs` ignores
direction. For drafts and queries these include the synthetic source.
Review costs count each distinct item once per arm, including arbitration.
The same review can be shared across arms, so use `review` for total labor.
Missing timings are unavailable. `per100` scales net effective positions
by trial count. `directions_per100_sources` uses the net distinct effective
directions per hundred distinct sources, including those with no results.

The change records use the one-based trial order and the blind item ID.
A change in rank alone is neither a gain nor a loss. For each unresolved
item, subtract its A multiplicity from its B multiplicity. Add only
negative weights to the confirmed net for `low` and only positive weights
for `high`. A shared unknown cancels if its exposure counts are equal.
For precision, weight by the opposite arm's display denominator first.

Read `decision` for each question separately. Only held-out families
contribute. The worst-case equal-budget net must stay positive after
dropping the strongest contributing family. Actual display precision
must hold or improve. Neither the misleading count nor its rate may
increase. Treat `withhold` (pending evidence), `do_not_adopt` and missing
common budgets as no recommendation. An exit of zero means that the
report completed. An `adopt` on a synthetic control tests the decision
rule only. It cannot establish a product improvement.

#### First offline report, 2026-12-31

The following labels and durations are **synthetic**. Both examples use
seed 73191 and the checked-in [review inputs](../scripts/e2e/fixtures/value).
The table shows confirmed effective positions for the link question.

| Input | Trials | Fixed A / B | Equal A / B | Natural A / B | Equal net bounds |
|---|---:|---|---|---|---|
| Calibration, all held out | 3 | 2/9 vs 2/9 | 2/3 vs 2/3 | 2/3 vs 2/5 | 0 to 1 |
| Layers, tuning | 4 | 3/12 vs 3/12 | 3/3 vs 3/3 | 3/3 vs 3/3 | 0 to 0 |
| Layers, held out | 3 | 1/9 vs 3/9 | 1/4 vs 3/4 | 1/4 vs 3/4 | 2 to 2 |

- **Calibration.** A shows `x,y` then `z` then nothing. B shows `w,x,y`,
  `v` and `q`. Four of six original link votes agree. The adjudicator
  accepts `w` as link evidence. It is weak for solving the task. B loses
  `z`, retains a disputed `v` and adds misleading `q`. B's natural link
  upper bound is 3/5. The equal task-help net ranges from -1 to 0.
  Neither axis qualifies. A takes 60 scripted seconds for link review.
  B lacks a timing. Natural refusals are 1/3 and 0/3.
- **Layers.** Seven trials produce eight review items across both arms.
  The two directions of the ice comparison count separately. The repeated
  direction costs one review. A and B have 3 and 5 effective directions
  and 2 and 4 distinct effective pairs. Both take 120 scripted seconds per
  axis in their own projections. The held-out fruit and pigment families
  each gain one effective item. The shared clock uncertainty cancels.
  Both axes pass this positive control with a leave-one-family-out net of 1.
- **Unrated scorer run.** On the four-note example above, the two arms
  show 6 and 14 positions over eight trials and have six common slots.
  The union has 14 review items. Without judgments they all remain
  pending. Do not infer eight useful additions from the display difference.

**Historical comparison.** The [December 30 baseline](https://github.com/askdaddy/MemoVault-SKILL/issues/56#issuecomment-8240855331)
used 102 held-out drafts, 98 with neighbors. The tag and full methods
recovered at least one neighbor for 41/98 and 78/98 drafts and recovered
58/296 and 120/296 known directions. At equal lengths both reached 41/98
drafts and the counts became 58/101 and 59/101. Of the 62 net directions
(68 gained, 6 lost), 61 came from extra positions. The 148 unconfirmed
positions among 268 displays are distinct from the separate experiment
hiding 148 existing pairs. Only aggregate arithmetic was checked here.
The private snapshot and per-item export were unavailable for this run.

**Independent human judgments.** No real ratings are available. The
20-query regression is a separate check on retrieval behavior.

**Observed use.** The historical window had no paired calls. Additional
citations and real task benefits remain unmeasured. No collection was
enabled. Omit the new offline options to keep the previous workflow.
