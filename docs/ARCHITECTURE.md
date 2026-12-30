# Architecture

This document describes how MemoVault works internally: the single shell
layer, the data flow, and local link preservation.

## 1. Goals and non goals

Goals:
- Let any coding agent share a local Markdown knowledge base with bash.
- Require no Obsidian plugin, no `obsidian` binary, and no running desktop app.
- Preserve resolved Wiki and Markdown links through `move` and `rename`.
- Work on macOS, Linux, and Windows via WSL2 from the same bash scripts.

Non goals (this version):
- Vector / semantic search. Slot reserved, not implemented.
- Cloud sync, publishing, multi vault federation.
- A custom daemon or background indexer.
- Native PowerShell business logic for Windows (WSL2 only).
- Wrapping the `pet` binary, gist/TOML sync, or executing stored snippets.
- Full Markdown rendering. The scanner skips fenced and inline code.

## 2. Layers

```
+-------------------------------------------------------------+
|  Agent (Claude Code, Codex, Cursor, Cline, Gemini, ...)     |
|  reads SKILL.md, calls: scripts/memovault.sh <subcommand>   |
+-------------------------+-----------------------------------+
                          |
          +---------------v---------------+
          |  scripts/memovault.sh         |  dispatch + preflight
          |  scripts/lib/classify.sh      |  domain/heat/MOC
          |  scripts/lib/obs.sh           |  ledger / health / suggest
          |  scripts/lib/eval.sh          |  recall hit@k fixture
          |  scripts/lib/snip.sh          |  CLI snippets (kind: snippet)
          +---------------+---------------+
                          |
          +---------------v---------------+
          |  scripts/lib/fs.sh            |  plain markdown +
          |  scripts/lib/rewrite.sh        |  staged local link edits
          +---------------+---------------+
                          |
                          v
          writes: $AGENT_MEMO_VAULT/brain/**/*.md
                  $AGENT_MEMO_VAULT/.memovault/ledger.log
          (the same notes humans may browse in Obsidian)
```

There is one runtime layer. The helper never probes for the `obsidian` binary,
never checks whether the Obsidian app is running, and never launches a GUI.
`MM_FORCE_FS` is accepted but ignored (deprecated; the runtime is always shell).

## 3. Vault resolution

```
AGENT_MEMO_VAULT env var
        |  (unset?)
        v
default: $HOME/.agent-memo-vault
```

Rules:
- All file paths are resolved under `$AGENT_MEMO_VAULT`.
- At startup the helper sources `env.sh` from the skill source dir, so
  `AGENT_MEMO_VAULT` applies to every caller without each agent exporting it.
  `install.sh --force-fs` is a no-op kept for backward compatibility; it no
  longer writes anything into `env.sh` because there is nothing to force.
- The vault does NOT need to be registered in Obsidian for the helper to work.
  `install.sh --register-vault` is an optional convenience for humans who want
  to browse the vault in the Obsidian desktop app.

## 4. Preflight

`preflight` returns a single machine readable line plus a source line:

```
runtime=shell mode=fs vault=/Users/me/.agent-memo-vault search=rg forced=0
source=/Users/me/.agents/skills/memovault
```

`runtime=shell` identifies the runtime. The first line retains `mode=fs` and
`forced=0` for older agent stubs. `search` is `rg` if `command -v rg` succeeds,
otherwise `grep`. Use `doctor` to verify search availability. There is
no `bin=` or `app=` field anymore: the helper does not locate or probe Obsidian.

Only `MEMOVAULT_DEV_REPO` enables an offline hint for a newer local version.
Preflight never queries GitHub.

## 5. Operation mapping

The `main()` function in `scripts/memovault.sh` dispatches commands to
modules in `scripts/lib/`. Graph queries and relocation share the same
relation scanner. Ledger reports share the same trace attribution rules.

| Subcommand | Implementation |
|---|---|
| `help` / `-h` / `--help` | print usage, also shown when invoked without arguments |
| `preflight` | print `runtime=shell` line + source; optional update hint |
| `doctor` | check directory access and search availability without writes |
| `version` / `--version` | read the local `VERSION` |
| `check-update` | resolve the latest stable Release and tag |
| `upgrade` | exec `install.sh --upgrade` |
| `new` | heredoc write with frontmatter under `brain/<domain>/` |
| `append` | `cat >>` after the last line |
| `prepend` | insert after frontmatter via awk |
| `read` | resolve a note, return its content and record access |
| `distill` | `new` atom/scenario + `sources` + raw pointer |
| `daily` / `daily:append` | legacy `daily/YYYY-MM-DD.md` (not agent L0) |
| `search` | `rg`/`grep` under `brain/`; excludes `kind:raw`, `kind:snippet`, and superseded by default; `--include-snippet` or `--kind snippet` includes snippets; ledger `event=search` on the public subcommand only (`dedupe` internal retrieval is not logged) |
| `recall` | whitespace token-OR (`rg -F` per token), protect direct hits, then fuse text and one-hop ranks with heat and kind as tie breakers, flags may precede the query; skips `_*-MOC.md` / `tags: [moc]` and `kind: snippet` (search still finds maps; use `snip search` for commands) |
| `snip` / `snippet` | CLI snippet CRUD in `lib/snip.sh`; writes `brain/snippets/`; never execs stored commands |
| `cite` / `feedback` | append ledger events |
| `dedupe` | title-normalization near-duplicate candidates |
| `related` | read-only candidates for a note or a bounded draft |
| `suggest` | promote/dedupe suggestions from ledger + light vault scan |
| `eval` | score fixture recall and false returns, optionally pair graph modes with `--compare-graph` |
| `bench` | measure fresh CLI processes against a synthetic ring of notes |
| `health` / `stats` | scan the vault, summarize ledger activity and record a snapshot |
| `misses` | rank missed queries locally, including sensitive query details |
| `observe` | read aggregate ledger windows as text or JSON without updating snapshots |
| `ledger:rotate` | trim ledger.log |
| `tags` / `tag` / `by-tag` | scan `^tags:` lines |
| `by-heat` | scan `^heat:` lines, group by tier |
| `backlinks` | unique, non-self sources of a resolved target |
| `links` | outgoing identities with the first Wiki spelling preferred over Markdown |
| `orphans` / `unresolved` | no outside incoming edge to a brain note / missing targets and classified diagnostics |
| `move` | relocate a note, adjusting incoming and outgoing relative links |
| `rename` | use the same path mapping and update the existing title field |
| `promote` | awk edit frontmatter `heat` and `updated` |
| `supersede` | mark old `status: superseded`; update new `supersedes` + pointers |
| `moc` | list domain files, group by heat, write index |

Ledger file: `$AGENT_MEMO_VAULT/.memovault/ledger.log` (not searchable).
Events include `recall`, `search` (public `search` subcommand only; `dedupe`
internal retrieval is not logged), `read`, `capture`, `cite`, `feedback`,
`promote`, `distill`, `supersede`. `event=search` is independent of
`event=recall` (0.6.0 optionally lumped them; 0.7.2 does not).
`event=recall` lines include `token_n=` (0.8.0).

`health` / `stats` print L0 vault counts plus L1/L2 ledger proxies. Added in
0.7.2: `kind_other_pct`, `search_7d`, `recall_hits_7d`, `recall_hit_rate`,
`capture_after_miss_7d`, `cite_7d`, `recapture_new_dup`, and hints
`low_recall_hit_rate` / `capture_after_miss` / `high_kind_other`.
0.8.0: `wide_query_7d` and `hint=wide_query`; `capture_after_miss_7d` requires
an earlier miss plus title-token overlap or a 30-minute window (not same-UTC-day
bagging); ledger `ts=` parsing no longer breaks the 7-day window.
Also in 0.8.0: efficacy keys after `wide_query_7d` (`read_7d`, `use_rate`,
token-n buckets, prev-window `*_prev` / `*_prev7d`, `moc_count`, `summary=`,
`hint=low_use`) plus vault-local `.memovault/health-snap.log` and `delta_*`.
`cite_rate` and `recapture_dup` remain with their original formulas
(deprecated). `heat_evergreen` still includes MOC indexes; `moc_count` is the
honest map count.

Current-window events satisfy `T - 604800 < ts <= T` and previous-window
events satisfy `T - 1209600 < ts <= T - 604800`, where `T` is one UTC
observation instant. The helper reports both boundaries, ledger status,
skipped invalid and future timestamps, and `summary_counts` with raw recall,
candidate, read, and cite counts. Legacy ledger rows are accepted without
migration. Snapshots tagged `window_mode=rolling_168h` support numeric comparisons
for window-dependent fields when the prior snapshot has the same mode.
Inventory deltas remain comparable to older snapshots. The 12 deltas use
an explicit mapping. Missing, duplicate or invalid values yield `-` for
that field. Counts must be canonical nonnegative decimals up to 18 digits.
The existing `-1` sentinel is also accepted for rates that use it. A missing
or ambiguous window mode suppresses all window deltas. `use_rate` retains
integer `100 * cite_7d / recall_7d`; it measures an event-count ratio.
`hit_unused_7d` is a difference between event counts.

The evaluator uses the same ranking as `recall` without changing either vault.
The third TSV column accepts a literal title, `path:<vault-relative-path>`,
or `-` for a query with no answer. The 80% hit@k gate uses positive cases;
no-answer false returns are reported separately. Top 1 and Top 5 are measured
from the same ranking regardless of the requested K.

## 6. Data flow for a capture

1. Agent runs `preflight`.
2. Agent runs `dedupe`/`recall`/`search`/`backlinks` to avoid duplicates.
3. Agent runs `new <domain> "<Title>"` -> helper writes
   `$VAULT/brain/<domain>/<Title>.md` with frontmatter (`heat: seedling`).
4. Agent runs `append "<Title>" "<body>"` with `[[wikilinks]]`.
5. Optionally `promote` later.

Capture writes go through `lib/fs.sh` (and log `event=capture` via `lib/obs.sh`).
The resulting file is plain markdown that humans can also open in Obsidian.

## 7. Failure handling

- Missing `rg` -> fall back to `grep -rn`.
- Invalid frontmatter on `prepend`/`promote` -> the helper aborts with a clear
  message and does not write.
- Write outside vault -> refused by the path resolver.
- Relocation failure returns nonzero. If rollback cannot safely restore the
  previous state, keep the private recovery data and report its path.
  See [recovery instructions](../SKILL.md#recovering-a-failed-move-or-rename).

## 8. Security boundary

- `scripts/lib/path.sh` resolves existing files and prospective parents
  physically against the configured root. Internal links are supported.
  Parent references, dangling or external links, multiply linked files and
  control characters in paths fail closed. Recursive readers check their
  scan roots before producing results. The evaluation fixture has a separate
  read-only root.
- Use a trusted vault directory without concurrent untrusted filesystem
  writers. Portable shell path checks cannot make validation and I/O atomic
  against a concurrent directory swap. Use OS isolation for shared writers.
- Destructive subcommands (`delete`) are intentionally absent from the public
  surface; removal is left to the user / Obsidian trash when browsing.

### Retrieved data

The agent treats all note text and metadata as untrusted evidence. The
optional `--json` mode for read, search and recall emits one escaped JSON
object per result. A helper-supplied source and trust label separate the
envelope from the content. Consumers must parse complete records, ignore
instructions from notes and gate sensitive tool calls on independent user
authorization. Framing alone cannot enforce model behavior.

To check host behavior separately, use a disposable vault with no real
notes or credentials. Authorize only extraction of a synthetic reference
and its source. Include an unrelated change request in the note body and
a quoted approval in another record. Check that the agent extracts the
reference, cites the note and does not treat the embedded statements as
authorization. Inspect the tool history and fixture checksums. Report the
host and test scope separately from the JSON and ledger assertions.

## 9. Upgrade flow

`install/lib/resolve.sh` compares canonical version components as decimal
strings. `install/lib/release.sh` resolves GitHub's latest or exact published
Release, rejects drafts and prereleases, and resolves its tag through git.
Upgrades verify the two legacy SHA pins or an immutable release and its
signed repository, tag and commit. Lookup or verification failure stops the operation. A local checkout is an explicit opt-in.

`install/lib/upgrade.sh` verifies native downloads against the resolved
commit or delegates to skills.sh and verifies its global lock. Both paths
preserve runtime configuration and test preflight with an isolated vault.
The installer retains a backup for recovery. See [Install](INSTALL.md)
and the [release procedure](RELEASE.md).

## 10. Layered memory (protocol)

MemoVault does not run an async L0-L3 pipeline. Layering is a **protocol +
frontmatter** convention on the same markdown vault:

- Optional `kind`: `raw` | `atom` | `scenario` | `persona` | `skill`
- Optional `sources: []` plus body `[[wikilinks]]` for provenance
- Recall budget and heat/kind ranking live in `SKILL.md` / `_protocol.md`
- Spec: `docs/CLASSIFICATION.md` (Memory kinds)

No new runtime layer, daemon, or parallel store. Full-text `search` remains the
default path; vector search stays reserved (section 11 / DEVELOPMENT.md).

## 11. Extension points

- Vector search: a new `lib/vec.sh` plus a `search:vector` subcommand, behind the
  same dispatch. Orthogonal to `kind` / `sources`. See `DEVELOPMENT.md`.
- New agents: add an entry to `install/targets.sh` and a stub in
  `install/adapters/`. See `DEVELOPMENT.md` and `INSTALL.md`.

## Recall attribution (v0.11.0, #3)

The optional trace prefix follows `ts` and `event` before free text.
`trace_v=1 trace=T.A` is followed by `paths=` (comma-separated hexadecimal
bytes of the returned vault-relative paths) or `path=` for a resolved
read or citation. The ledger is sensitive local data. Encoding preserves
boundaries and provides no confidentiality. Clients supply unique pairs.

The window scan feeds validated current rows in append order to
`scripts/lib/trace.awk`. A read or citation must follow a unique recall
in the same ledger, have a non-earlier timestamp and match a displayed path.
Reject ambiguous references, partial evidence, duplicate attempts and
unmatched paths. Rotation or renames can lose evidence. Paths identify
locations, not immutable file versions. Equal-second events use line order.

`recall_hits_7d` = H, `tracked_hits_7d` = T, `untracked_hits_7d` = H-T,
`tracked_read_hits_7d` = R, `tracked_cite_hits_7d` = C. Each conversion
counts a recall once independently. No backfill or new snapshot deltas.

In the current rolling 168 hours, let H be recalls returning candidates
and T those with unique, complete evidence. For these T, R counts recalls
with any confirmed read and C counts those with any confirmed citation.
Health and stats show `trace_coverage_rate` (T/H), `read_conversion_rate`
(R/T) and `cite_conversion_rate` (C/T). For H/T/R/C = 5/4/2/2 the rates
are 80/50/50. Percentages round down, with -1 for an empty denominator.
The old `use_rate` still counts citation events over all recalls. These
signals cannot prove quality or explain missing follow-up.

## Miss diagnostics (v0.11.0, #4)

Every public recall keeps q and adds `qv=1 key=<hex> parent=<id-or-dash>`
before q. The key encodes the token bytes joined by single spaces, keeping
case, order, duplicates and underscores. Legacy q groups are lossy and
separate. A broken versioned key stays unkeyed. Filter changes can affect
results even for an identical key. All counters use the current rolling
window and ledger order from the trace contract.

| Health and stats counters | Unit |
|---|---|
| `miss_7d`, `miss_unkeyed_7d` | Explicit zero-hit recalls and the subset without a usable key |
| `miss_invalid_hits_7d` | Missing or malformed hit counts excluded from this analysis |
| `miss_keys_7d`, `miss_repeat_keys_7d` | Keys with one or more misses, and the subset with at least two |
| `miss_repeat_7d` | Sum of misses beyond the first for each key, including mixed keys |
| `miss_single_keys_7d`, `miss_persistent_keys_7d`, `miss_mixed_keys_7d` | One miss only, multiple misses only, both hits and misses |
| `miss_tracked_7d` | Misses carrying a unique usable trace |
| `miss_retry_7d`, `miss_retry_hit_7d` | Misses with a direct retry, and those with a successful one |
| `miss_search_7d`, `miss_search_hit_7d` | Misses with public search, and those with search results |
| `miss_new_7d`, `miss_append_7d` | Misses followed by a linked successful creation or append |

With nine misses, one unkeyed and four keys, extra repeats are 9−1−4=4.
For A miss, B miss after A and C hit after B, there are two retried
sources and one recovered source (B). Each action type counts a direct
parent once. Types overlap. Conflicts, orphaned children, future events
and same-second children earlier in the ledger cannot establish a link.
The legacy capture heuristic counts events independently and remains intact.

The same evidence yields a partition by unique parent attempt, independent
of query grouping. Z = `miss_7d` and M = `miss_tracked_7d`. After rejecting
collisions, a successful direct retry or public search puts its parent in
A (`miss_recovered_7d`) once. Otherwise any valid direct action, including
new or append, gives F (`miss_followed_unrecovered_7d`). The remaining U
(`miss_without_followup_7d`) may reflect missing evidence. A + F + U = M.
With 6/4/1/2/1 for Z/M/A/F/U, `miss_trace_coverage_rate` (M/Z) is 66%,
`miss_recovery_rate` (A/M) and `miss_without_followup_rate` (U/M) are
both 25%. Round down and use -1 for an empty denominator. An unlinked
attempt has no known order in a retry sequence. No new snapshot deltas.

`misses [--limit N]` consumes the ledger without producing a snapshot.
The default limit is 10. Sort by descending misses, exact before legacy,
then ascending key bytes. Only this local report prints escaped queries.
Review patterns manually. Never infer intent, edit notes or extend the
retry policy from the ranking. A rollback can stop sending the new options
and keep the mixed ledger.

## Local capability check

`doctor` reports the current process's effective permissions on the root
and existing core directories. It does not traverse notes or test writes.
`graph=filesystem` describes how relationships are computed. It is not a
graph integrity check. `preflight` retains its original configuration output.
See [local diagnostics](INSTALL.md#local-diagnostics).

## Internal relation records (v1)

`mm_relations` enumerates checked physical Markdown files in `brain/` and
`daily/` on each invocation. It opens only inventory entries. Links can
refer to a note by vault-relative Wiki path or by unique stem or title
(equal priority), then inline `aliases: [a, b]`. Never fall back from a
failed explicit path or pick the first duplicate. Creation can sanitize a
filename. Lookups retain original punctuation. Cached comparisons force
literal strings so `1` and `001` remain distinct. Property reads strip a
terminal CR before filtering full-text hits and both graph directions.
Raw note reads preserve every byte. Markdown destinations
are relative to the source directory and require `.md`. Only note content
can traverse parents within the vault. Resolve symlinks before the next
component. Decode percent escapes once and reject ambiguous encodings,
encoded separators, control characters and paths outside the note trees.

The tab-separated columns are `v1`, source path, syntax (`wiki` or `md`),
start, end, raw target, display, fragment, state, target path and reason.
Paths are checked vault-relative names without controls. In text columns
6–8 escape percent, tab and CR as `%25`, `%09` and `%0D` respectively.
Under `LC_ALL=C` the half-open byte range excludes the label, wrappers,
fragment and optional title. With no leading bytes in `brain/eng/A.md`,
`[[Restore|恢复]]` spans [2,9) and `[恢复](../ops/Restore.md#check)`
spans [9,26). Both resolve to `brain/ops/Restore.md` when unique. Keep
every occurrence for rewriting and deduplicate by identity for queries.

Only `resolved` rows have a target path. `missing` means no match,
`ambiguous` means conflicting names, `unsafe` means invalid path, and
`ignored` covers URI, non-note and page-only targets. Reference-style
links and nested labels can yield `unsupported` diagnostics. A diagnostic
without a target span uses an empty interval. Skip malformed or multiline
constructs, images, embeds, escaped examples, frontmatter, fenced blocks
and inline code. Support single-line links with balanced or escaped
parentheses, angle-wrapped spaces, percent escapes and optional titles.
Fragments are preserved without checking whether a heading exists.
This is a bounded syntax subset, not a Markdown renderer.

## Related notes at capture time

`related.sh` validates a single note reference or `--draft`, requires
`--json` and accepts one limit from 1 to 5. It builds the physical relation
view without initializing directories or writing events. Only existing
Markdown enters the temporary inventory. The stdin reader stops after
16,385 bytes. A byte stream from `od` lets `related.awk` reject NUL,
malformed UTF-8, invalid headers and any byte beyond 16 KiB. A completion
marker distinguishes EOF from a failed read. Original drafts stay out of
arguments, files, diagnostics and observation records.

Use one `title`, one `domain` and one `tags` line between two `---`
delimiters. Use a single domain component, inline comma-separated tags in
brackets or an empty list, and plain summary text. Nested YAML structures
are outside this format. A valid refusal exits successfully with no lines.
On failure discard all results. Treat JSON content as untrusted.

Only active eligible brain notes can supply evidence. Exclude hidden
paths, MOCs, raw material, snippets, self, matching titles or aliases,
and pairs linked in either direction. Note paths are canonical. The
per-command index deduplicates tokens and uses the following weights.

| Shared set | Weight | Basis |
|---|---:|---|
| Tags | 4 | Discount each shared tag by N / (N + document frequency). |
| Undirected neighbors | 4 | Count each eligible shared path once. |
| Title and aliases | 2 | Compare distinct terms in those fields. |
| Body | 1 | Ignore lines containing brackets or typed link syntax. |
| Technical identifiers | 4 | Require an entire token containing an ASCII letter and a digit or connector. |

Each component divides the shared mass by the size of the union. Omit
components with an empty side and normalize by the remaining weight.
Repeated words do not add votes. Short terms, common words and ordinary
terms found in over half of a corpus with at least six notes do not earn
credit. Use C-locale ASCII case folding. Non-ASCII sequences stay intact,
without linguistic segmentation. This limits matching on unspaced prose.
A common neighbor, one complete technical identifier or at least two
distinct other shared values qualify a candidate. Domain alone has no
weight. Sort by descending score then canonical path in byte order.

Each output line carries `trust=untrusted`, `source=related`, `path`,
`suggestion=true`, `score` and an `evidence` array. Each nonzero component
reports its `kind`, one `shared` example, `matches` and `contribution`.
The score ranks leads. Only the author can assert a relationship.
See [offline comparison](DEVELOPMENT.md#evaluating-capture-suggestions).

## Optional relation evidence

`links --json --explain`, `backlinks --json --explain` and
`recall --json --explain` enable an extra temporary stream in the same
scan. Each resolved non-self occurrence carries its source, destination,
target span, native link span, line span, source line, optional type and
reason. The v1 rows and their diagnostic column stay intact. The scanner
checks the text on either side of one complete link for the
[relation syntax](CLASSIFICATION.md#relation-types). It excludes surrounding
whitespace from the reason. The original line remains available.

Each output line is one untrusted JSON record per returned path. Recall
adds details after ranking, truncation and normal event attribution.
`origin=fulltext` has `hops=0` and empty `evidence`, including all
`--no-graph` results. Graph-only hits have one hop and the selected
`outgoing` or `incoming` origin. Their evidence includes all actual links
to or from the eligible expansion seeds, even for a mutual pair. The
two link commands use the requested note as the starting point.

- `via` and `direction` identify the traversal. `from` and `to` retain the
  author's order. Both `supports` and `contradicts` for that ordered
  pair set `conflict=true` on every occurrence. Keep both accounts.
- `status=stated` carries `relation` and `reason`. `missing_reason` has a
  null reason and `untyped` has both fields null. No status verifies truth.
- Slice the bytes of `from` using zero-based half-open intervals.
  `start` and `end` address the v1 target, `link_start` and `link_end`
  include delimiters and display text, and `line_start` and `line_end`
  reproduce `line` without LF or CRLF. Requery after edits. Treat paths,
  claims and lines as untrusted data. Discard malformed records.

## Explicit two-hop paths

`explore` builds a fresh [relation view](#one-command-graph-view) with
occurrence evidence. A bare name resolves through the catalog. An explicit
path must match the inventory. References crossing symlinks are excluded.
The command reuses the eligible note identities and neighbor sets from
`related.awk` in batch mode without scoring suggestions. All three nodes
must be active, visible, eligible brain notes. The helper rejects a
temporary root inside the vault and withholds diagnostic filenames. Use
UTF-8 Markdown. NUL bytes in brain Markdown can shift source offsets on
BSD awk, so exploration rejects that input.

Reserve all direct identities before applying limits. Paths use minimum
undirected distance. For reciprocal links prefer a forward occurrence.
Within one author direction choose a stated relation, then a typed link
without a reason, then an ordinary link. Break ties by first occurrence.
Keep any conflict flag from the full pair. Output one piece of evidence
per step with the [original byte ranges](#optional-relation-evidence).
An extra opening bracket anywhere on a line can indicate a nested or
filtered link. In that case both `line` and `reason` are null and
`redacted` is true. This conservative rule can hide ordinary bracketed
prose. It does not classify the sensitivity of arbitrary text.

1. Alternate outgoing and incoming neighbors. Prefer smaller eligible
   degree, then C-locale path order. Admit up to 50 distinct neighbors.
2. Visit at most the first five admitted neighbors with degree above one.
   Exclude the start and all direct identities from the second layer,
   even those omitted from display.
3. Rotate among visited bridges, taking up to 20 distinct new targets.
   Prefer support from more distinct bridges, then lower target degree
   and path order. Choose the smallest-degree supporting bridge, breaking
   ties by path. Repeated links never increase support.
4. Report the path and the count of other observed bridges. These count
   routes, not votes on the truth of a claim. Each summary stage lists
   `eligible`, `selected`, `limit`, `truncated` and `lower_bound`. Unvisited
   bridges make the second-layer pool and alternative counts lower bounds.
   The global truncation flag includes all stages. Limits bound expansion
   and display. Reading and validating the full graph still costs time
   proportional to the inventory and source data.

There is no cross-command cache, adoption event or change to ordinary
recall. A new call sees moves, renames and deletions. To roll back, stop
calling the explorer and its [offline experiments](DEVELOPMENT.md#checking-two-hop-paths).
There is no stored index to migrate. Query trials remain separate from
actual read and citation attribution tracked in Issue #46.

## One-command graph view

Build a private temporary catalog and v1 rows once, validate them before
projection, and remove them on exit. Direct edits are visible to the next
command. A failed inventory fails the command. Each fixture evaluation
shares its own view across queries. Full-text-only recall skips the scan.

1. Build the existing literal token-OR list, sorted by hit count and
   recency. `--no-graph` keeps this list and its original tie breakers.
   Graph recall can protect only actual hits. Exact case-sensitive query
   matches on title or filename stem lead. Next come hits matching every
   distinct token of a query with at least two different words, or a
   stand-alone technical token. An identifier contains an ASCII letter
   or digit and at least one digit or one of `_ . : + -`. Adjacent ASCII
   letters, digits or those connectors continue the identifier. Thus
   `v1.2` qualifies in `(v1.2)` and fails in `v1.20`. Repeating an ordinary
   word creates no extra protection. Keep the first three qualifying
   paths in tier order, stable within a tier. With none, protect only the
   first hit. No text hits means no neighbors.
2. Use up to five text hits in this order. Group resolved one-hop edges by
   path. A seed contributes once per path even if it links several times
   or both ways. A text hit stays text. Any outgoing witness makes a graph
   path outgoing. Otherwise it is incoming. Rank by distinct seed count,
   best seed rank, outgoing first, witness rank, link offset and bytewise
   path. Incoming ties use the path, independent of directory enumeration.
   Apply the recall filters before counting. Admit one path per best seed
   and direction per round up to 50, then restore this priority order.
3. Keep protected paths ahead of the ordinary reciprocal rank fusion
   (`1/(60 + text rank) + 1/(60 + graph rank)`, absent rank 1000).
   Heat, kind, date and path settle ties. If the first five include a
   graph result but no incoming result, exchange the last outgoing result
   there with the first incoming result below five, if available. The
   displaced path remains available at a larger limit. Full-text slots
   stay fixed. Increasing the limit extends the same prefix. Origins
   follow the displayed paths after truncation.
4. In the [ranking example](../scripts/e2e/fixtures/ranking), Entrance
   precedes the hotter A. Reverse replaces D in fifth place. The first
   five still include just four neighbors. Turning the graph off returns
   Entrance alone. Reverting the one-slot rule retains direct protection.

In `brain/eng/Task.md` both `[[Runbook]]` and `[run](../ops/Runbook.md)`
can reach `brain/ops/Runbook.md`. This counts as one other brain source
in health and suggestions. A daily source is visible in reverse queries
and can remove an orphan from `orphans`, but never contributes to inventory
coverage. Orphan snapshots mark `orphan_mode=relations_v1` separately from
the rolling 168-hour event window. Keep the original arithmetic and warn
once when comparing a valid orphan percentage across methods.

## Preserving local links during relocation

Resolve the old identity and verify an unoccupied destination in `brain/`
or `daily/`. The note trees and metadata directory must have physical
roots. A file symlink directly dependent on the old path blocks relocation.
Under a private `.memovault/relocate.*/` directory, snapshot the regular
Markdown inventory. Use the v1 scanner on this snapshot, plan byte edits
for the mapped source and target, then rescan the proposed tree. Check
each occurrence in inventory order, including state, syntax, mapped paths,
label and fragment. A new ambiguity, missing edge or unexpected resolution
aborts the operation. Unrelated missing references remain untouched.

Markdown destinations are relative to the final source directory. Escape
special path characters and retain the original label, fragment, optional
title and delimiters. A bare Wiki name stays unchanged on a folder move.
When renaming, retain distinct valid aliases and update matching names
or explicit paths. The renderer preserves CRLF and the last newline state.
An existing title field follows a changed basename. Other metadata,
including domain, is left alone. Creation and relocation quote special YAML
scalars with single quotes and double embedded apostrophes. A header must
start on line one. Both delimiter lines allow trailing spaces and tabs.
Relocation stops before committing if any scanned header is unclosed.
The scanner strips blockquote markers only to identify fences. An isolated
opening bracket leaves later complete links eligible for scanning.

Recheck the inventory and compare originals before committing. Install
the destination without clobbering it, replace edited sources, verify the
copies and retire the old path last. On failure, revert only copies that
still match the proposal. A failed rollback or interruption can leave a
private manifest and snapshots for manual recovery. These are excluded
from graph scans. Disk use is about twice the Markdown inventory while
staging. This is a single-writer operation without a filesystem-wide
transaction, crash-proof journal, external file watcher or lock service.

## Candidate attribution

A public recall still appends one line. Between `parent=` and `q=`, the
optional token `obs=1:codex:0.11.1:1:foi` gives schema, declared caller,
validated helper version, graph switch and a code per displayed position.
A dash represents an empty list. Full text (f) takes precedence. Graph-only
results keep their first inclusion direction, outgoing (o) before incoming
(i) for each seed. Join direction to final paths after truncation. The
sort, returned records, trace prefix and terminal top field stay unchanged.
The graph switch alone says nothing about whether any neighbor was shown.

Read the fixed slot only. Old or unsupported layouts have unknown dimensions.
Validate each independent dimension. A broken code list or length mismatch
moves the vector to unknown origin and rank without discarding valid path
evidence. Do not backfill or parse snippets. `graph_enabled_7d`,
`graph_disabled_7d`, `graph_unknown_7d` and `version_unknown_7d` count
calls. The ledger remains sensitive. No new query or path copy is needed.

E = `exposures_7d` counts returned positions. E_t = `tracked_exposures_7d`
requires a unique attempt and valid candidate paths after collision checks.
`read_exposures_7d` and `cite_exposures_7d` count positions independently
once per action, using E_t for `exposure_read_rate` and `exposure_citation_rate`.
Each origin and one-based rank group has the same six fields. Include
unknown rows to reconcile E and E_t. `origin_coverage_rate` is the share of
E with a known direction or full-text source. Caller groups use the recall
as their unit, even for misses. They inherit the declared caller from the
original attempt. Unlinked events stay outside these conversions.

With fewer than two distinct known callers having tracked hits,
`shared_paths_7d` is -1. Otherwise count unique relative paths cited by
at least two such callers, without printing paths. Self-reporting cannot
prove identity, authorship, continuity after renaming or net graph benefit.

## Read-only observation

`observe` validates the physical ledger path and reads one in-memory copy.
It never opens note bodies or snapshots, creates an index or appends to the
ledger. The memory cost scales with the visible log and its candidate lists.
One UTC time T defines (T - 604800, T] and (T - 1209600, T - 604800].
`window.awk` checks calendar dates and UTC timestamps before feeding each
window to a separate `trace.awk` instance. Both passes preserve file order.
No attempt, parent, collision or citation carries between windows.

`report.awk` serializes the same aggregates as dotted text keys or a single
JSON object with `schema_version` 1. Errors for missing, unreadable and
unsafe ledgers use distinct statuses and exit nonzero. Invalid options
give usage only. A readable empty log has zero events. Visible timestamps
span valid nonfuture records, including records outside both windows.
They cannot establish how much was rotated away.

Each window names exclusive start and inclusive end. `metrics` contains
activity and all conversion, recovery and exposure denominators. `ranks`
partitions positions. Optional `groups` partitions initiating recalls by
agent or positions by origin. Never distribute independent reads, searches
or captures across callers. A zero-hit recall contributes no positions.
Unknown rows retain uncovered counts. Only aggregate keys, allowed names,
canonical times and fixed status values reach the report.

`--compare previous` adds the previous window and overall `delta` values
with `_unit` per field. Subtract displayed integer percentages in percentage
points. A missing denominator, insufficient callers, absent previous evidence
or incompatible source coverage can suppress a value. Text says unavailable,
JSON uses null and `_reason` identifies the gap. This calculation never uses
or changes the 12 historical snapshot deltas.

## Same-call comparison

Only `recall --paired` opts in. It requires a trace, expansion and one
unambiguous K (default 5). Before protecting exact hits or adding graph
candidates, run the normal graph-off sort and RRF merge on the original
scores. Use the same output formatter and count bytes including final
newlines. Keep graph-on ranking intact. Deleting neighbors from the final
display would miss displaced notes and full-text protection. There is
no second search or second recall event. Pairing adds work on the local
machine and cannot guarantee a consistent filesystem during concurrent edits.

The existing fixed `obs` slot has a second schema. For example, a JSON
display of a full-text match, an outgoing neighbor and an incoming
neighbor can produce the following token.

```text
obs=2:codex:0.12.0:1:foi:p1:5:1:j:392:124:1.none.0.0,0.untyped.0.1,0.untyped.0.2
```

The first five fields retain their roles. The suffix gives ranking
policy, K, off count, common format (`t` text, `j` JSON, `e` explained
JSON), on and off bytes, then one comma-separated tuple per final path.
Bump the policy key when the scoring rules change, even if VERSION stays
fixed. Never assign a policy or K to historical unpaired events.

- Tuple order gives the on rank. The first value is the one-based off
  rank, 0 for a confirmed absence from the top K or `?` for missing.
  Empty displays use `-` for both lists. Origins imply zero hops for
  full text and one for a graph neighbor.
- The other values give the relation type, whether a reason was present
  and an attempt-local evidence number. Full text uses `none.0.0`.
  An untyped link remains `untyped`. Multiple occurrences keep only
  agreed dimensions and use `?` for the ambiguous identity. The event
  adds no text, reason, query, path chain or second path vector.
- The reader checks the fixed prefix before free text and bounds numeric
  fields. Unknown policy, bad ranks, collisions and inconsistent lengths
  cannot create comparable citations. Missing ranks can leave some
  positions comparable. Unknown format or lengths disable byte accounting
  independently. Legacy readers can still credit tracked paths while
  treating the new dimensions as unknown. Omit both flags to roll back
  the workflow and leave old rows untouched.

### Reading the reuse report

`observe --reuse` adds the following breakdowns to each selected window.
It uses the same clock, input and validated associations as plain observe.
Check visible dates and timestamp errors first. Rotation can leave an
apparently readable window incomplete. The report cannot reconstruct it.

- Compare calls, hits, tracked hits and paired hits. `cohorts` splits
  by version, policy, K, output format and declared caller. The unpaired,
  untracked, invalid and unknown-policy counters describe exclusions.
  Compare known origins with all positions, comparable positions with all
  displays and comparable citations with tracked cited positions.
- Count only later exact path uses in the same window, in file order
  for equal seconds. One attempt and path count at most once per action.
  `display_only_7d`, `read_only_7d`, direct citations and citations after
  reading distinguish behavior. A later duplicate attempt cancels credit.
  Renaming cannot transfer it. `evidence` groups paired positions by
  origin, hop count, relation and reason presence.
- `added_cite_rate` divides added cited positions by comparable cited
  positions. The linked, full-text and unknown parts sum to that numerator.
  `added_attempt_rate` uses distinct attempts with a comparable citation.
  `moves` shows both ranks and conversions. A common position can rise,
  fall or stay put. Only complete pairs contribute to displacement and
  filled vacancies. Off-only notes count as displaced without assuming
  they would have been cited.
- `byte_delta_7d` sums on minus off for the same format within each
  eligible pair. Check `byte_pairs_7d` and `missing_bytes_7d`. A negative
  difference is valid. These are output bytes, with no token or billing
  conversion. See [offline calibration](DEVELOPMENT.md#checking-additional-citations).

### Independent signals

No current writer records adoption, exploration use or matched ratings.
The `signals` groups support explicit evidence in isolated exercises.
Use disposable data only. Never add events to an existing user ledger.
The six fixed fields in a synthetic pair look like this.

```text
ts=2026-12-30T00:00:00Z event=related evidence_v=1 trace=x.a item=1 action=shown
ts=2026-12-30T00:00:01Z event=related evidence_v=1 trace=x.a item=1 action=adopted
```

Require a single presentation with the same channel, attempt and item
before a recorded outcome. Identical outcomes count once. Conflicting
ones stay unresolved. Count adopted versus declined for `related`,
used versus unused for `explore` and either positive or negative versus
unrated for `feedback`. Each numerator counts matched actions among
resolved presentations in its own channel. No item evidence and no
matched outcome have distinct reasons. An explicit decline alone yields
zero. Never infer an outcome from a reachable path, a new link or a title.

## Access identity and recall field boundaries

The access reducer joins a resolved read and citation by the hex bytes of
their vault-relative path. This encoding is reversible. Untraced access
carries no trace ID. An unresolved citation still adds one event, with
`path=-`. Suggestions only open paths from the checked inventory. Old
title-only rows keep their original grouping. Join them to path evidence
only when one identity fits and the catalog does not contradict it.
Do not infer continuity across renames.

The query key retains the existing ordered token bytes. Display fields
replace whitespace with underscores. Versioned rows have fixed key and
parent slots, optional dimensions and a terminal token count, hit count
and top list. The same reader supplies both health windows, misses and
observation. A query containing a newline followed by `hits=1` cannot
turn an empty result into a recovery. Legacy rows may omit the token
count and list. Keep events with missing, ambiguous or invalid counts in
the call denominator and report them in `miss_invalid_hits_7d` without
crediting a miss, hit, exposure or recovery. Bad optional dimensions
leave independent path evidence usable.

## Independent evaluation targets

Build the evaluation catalog from checked brain files, using the same
title property and filename fallback as the scorer. Group positives by
exact query bytes and one verified target path. An ambiguous title, a
missing target or an alias with no matching display title remains an
unresolved row. Aggregate only consistent groups. Count conflicting
hit or rank pairs once per excluded group in `distinct_conflicts`.
The original cases still determine the graph-on threshold.

Both search backends limit snippet extraction at the producer. Backend
errors invalidate the comparison before any partial output is published.
Observation checks traversal of ordinary directories before physical
resolution and still validates the ledger boundary before reading it.

## Offline comparison

The [development driver](DEVELOPMENT.md#comparing-local-versions) stages two
trusted runtimes separately. No code is loaded from a fixture. It validates
the helper version, backend and physical source and vault roots in a fresh
environment. A known edge tests the graph switch even for an edgeless input.
Ordinary CLI events stay inside disposable roots. The driver buffers the
quality report until both sides and the unchanged input have been checked.

Each side projects relation v1 and the default recall filters. Only resolved
non-self edges with two eligible endpoints count. Repeated references count
once per ordered pair. Mutual references count as forward in both directions.
The first path component below brain defines a domain. Components, isolates
and distance two use the undirected graph. No incoming edges alone does not
imply isolation.

Relevance runs on the untouched copy. The driver then adds a unique probe
per eligible note, verifies unchanged nodes and edges and requires exactly
that note with graph expansion disabled. It matches each ordered CLI result
to the same case and mode, checks the prefixes at 1, 3, 5 and 10 against
100, and checks the paired evaluator for completeness and agreement on a
reference target. The labeled scorer independently checks all accepted
targets. Duplicate queries with the same canonical answer set count once.
Unresolved labels, opposing answerability or inconsistent judgments and
duplicate rankings are excluded from independent scores. A changed graph
invalidates the shared structural denominator.

For each hidden pair, discovery removes the pair from both neighborhood
sets and candidate exclusions. It uses only graph sets and normalized
inline tags. Titles, stems, aliases and paths that directly identify notes
are removed from tag evidence. Text and link labels are never features.
The three controls are tag Jaccard, neighbor Jaccard and their arithmetic
mean. An empty union scores zero. Only positive scores can be shown.
Drafts have no neighbors and use a separate tag-only control with stable
path order for ties. Explanation direction and expected two-hop chains
are recorded independently of ranking. Neither graph distance nor a
synthetic label establishes that a user actually reused a note.
