# SDD-RIPER process record

This is the spec-driven process record for MemoVault. SDD = Spec-Driven
Development. RIPER = the five phases every change moves through: Research,
Innovate, Plan, Execute, Review.

It is both the methodology charter and the running log of decisions.

## 1. The workflow

```
Research  ->  Innovate  ->  Plan  ->  Execute  ->  Review
  read only    compare       spec        implement    verify
               options       (approved)  exactly      vs plan
```

Phase rules:
- **Research**: read code, docs, external facts. No edits. Ask when uncertain.
- **Innovate**: enumerate design alternatives and tradeoffs. No edits.
- **Plan**: produce a concrete spec (files, names, behavior). Must be approved by
  the user before any write. This is the "Spec" in SDD.
- **Execute**: implement exactly the approved plan. No scope creep.
- **Review**: verify against the plan, the naming contract (`AGENTS.md` section
  2), and the no-emoji rule.

Hard rules:
- Research/Innovate/Plan are read only. Execution without an approved plan is a
  violation.
- Open questions go to the user; the agent does not decide them autonomously.
- Every phase's output is recorded below as an entry.

## 2. Entry template

Append a new entry per change:

```
### YYYY-MM-DD - <short title>
- Research: <what was read, key facts>
- Innovate: <options considered, tradeoffs>
- Plan: <approved spec: files, names, behavior>
- Execute: <what was written, files touched>
- Review: <verification result, deviations>
```

## 3. Foundational entry: project creation (2026-07-13)

### Research
- Read existing skills in `~/.agents/skills/` (lark-*, byted-ark-seedream) to
  learn the SKILL.md convention: YAML frontmatter (`name`, `version`,
  `description`), optional `references/` and `scripts/`, `package.json`,
  `INSTALL.md`.
- Pulled the official Obsidian CLI reference from
  `help.obsidian.md/Extending Obsidian/Obsidian CLI.md` (saved locally as
  `/tmp/obsidian-cli-reference.md`, 1534 lines). Key facts:
  - The CLI is bundled with the Obsidian desktop app (installer 1.12.7+), not an
    npm package.
  - The Obsidian app must be running; the CLI connects to the live instance.
  - A vault is identified by being registered in Obsidian; the CLI selects by
    active vault, `vault=<name|id>`, or cwd.
  - Rich surface: create/read/append/prepend/move/rename/delete, daily:*,
    search/search:context, tags/tag, properties/property:set, backlinks/links/
    unresolved/orphans/deadends, tasks, templates, vault/vaults.
- Inspected the local machine:
  - Obsidian 1.12.4 installed (below the 1.12.7 CLI requirement).
  - `obsidian-cli` binary absent from the app bundle; `/usr/local/bin/obsidian`
    not registered.
  - An existing personal vault is registered at
    `~/Library/CloudStorage/OneDrive-Personal/Notes.md`.
  - Vault registry file: `~/Library/Application Support/obsidian/obsidian.json`
    with shape `{"vaults":{<id>:{path,ts,open}}, "cli":bool}`.

### Innovate
- Dependency model: (a) depend on a third party npm CLI, (b) official Obsidian
  CLI, (c) self contained bash only. Chose (b) per the user, with (c) as the
  fallback layer (hybrid).
- Runtime mode: require app running vs hybrid fallback. Chose hybrid so capture
  still works when Obsidian is closed.
- Vector search: build now vs defer. Chose defer (Phase 2); v1 = full text +
  tags + backlinks, all native to the CLI.
- Vault identity: arbitrary path vs Obsidian registered vault. Reconciled by
  resolving `$AGENT_MEMO_VAULT` as a path and ensuring the installer registers
  that folder as an Obsidian vault named `agent-memo-vault`; the helper `cd`s
  into it so the CLI selects it by cwd.
- Naming: keep `obsidian-brain` vs cohesive `agent-memo-vault` stem. Chose
  `agent-memo-vault` to avoid leaking the implementation and to stay cohesive
  with the skill name.
- Classification: domain folders + heat tiers. Heat uses text tiers
  (`seedling`/`growing`/`evergreen`) because of the no-emoji constraint.

### Plan (approved)
- Naming contract as in `AGENTS.md` section 2.
- Repo layout as in `AGENTS.md` section 3.
- Skill surface: `preflight`, `new`, `append`, `prepend`, `read`, `daily`,
  `search`, `tags`, `by-tag`, `backlinks`, `links`, `orphans`, `unresolved`,
  `move`, `rename`, `promote`, `moc`, `by-heat`.
- Hybrid implementation: `lib/cli.sh` (official CLI) and `lib/fs.sh` (pure fs)
  behind one dispatcher.
- Installer: copy skill to `~/.agent-memo-vault-skill/`, scaffold vault at
  `~/.agent-memo-vault/`, optionally register vault into `obsidian.json`, and
  inject pointer stubs into each target agent's rules location.
- Supported agents: claude, codex, opencode, cline, cursor, crush, gemini,
  copilot, trae, pi.
- Vector search explicitly out of scope for v0.1.

### Execute
- Wrote `AGENTS.md`, `CLAUDE.md`, `README.md`, `SKILL.md`, `VERSION`.
- Wrote `docs/`: ARCHITECTURE, CLASSIFICATION, CLI-REFERENCE, DEVELOPMENT,
  RIPER, INSTALL.
- Wrote `scripts/memovault.sh`, `scripts/lib/cli.sh`, `scripts/lib/fs.sh`,
  `scripts/lib/classify.sh`.
- Wrote `install/install.sh`, `install/targets.sh`,
  `install/adapters/<agent>.{md,mdc}` for all supported agents.
- Wrote `templates/note.md`, `templates/daily.md`, `templates/moc.md`.

### Review
Self-tested against bash 3.2.57 with a throwaway vault. Findings and fixes:

- Caught and fixed a parse error: a `case` pattern with a `[...]` glob class
  before a space (`*[Nn]ot found*)`) is rejected by bash 3.2. Replaced with a
  lowercased value and a quoted literal (`*"not found"*`). Documented the rule
  in `DEVELOPMENT.md`.
- Fixed false cli mode: on this host `obsidian` resolves to the GUI app binary
  (Obsidian 1.12.4, below the 1.12.7 CLI requirement), which exits 0 with
  `Vault not found.` Detection now does a functional probe (`obsidian version`,
  backgrounded with a manual timeout, output validated) instead of trusting
  binary presence plus a running app.
- Fixed path traversal: `mmfs_move` validated with a string prefix match, so
  `$VAULT/../escape` passed. Now rejects any `..` path segment and re-checks
  the canonicalized destination.
- Verified round trips in fs mode: new/read/append/prepend/search/tags/backlinks/
  links/orphans/unresolved/promote (seedling->growing->evergreen)/moc/by-heat/
  daily:append, plus move/rename within `brain/`.
- Verified installer `--dry-run` renders stubs and resolves placeholders for
  every supported agent.
- Naming contract (`AGENTS.md` section 2) upheld; no emoji in any file.

## 4. Entry: always-on memory protocol (2026-07-14)

### Research
- User asked whether triggering must be explicit or can be automatic.
- Confirmed the mechanism: skill "trigger" is always the agent's own decision
  based on loaded instructions; there is no OS-level hook without extra
  integration. opencode keeps `~/.config/opencode/AGENTS.md` in context every
  turn, so an always-on instruction there is effectively automatic.

### Innovate
- Passive pointer stub vs proactive protocol vs event hooks. Chose the proactive
  protocol embedded in the always-loaded instructions (reliable and cross-agent);
  deferred true event-driven hooks (opencode plugins, Claude Code hooks) to a
  later phase.
- Split behavior: recall (read) fully automatic; capture (write) semi-automatic
  (propose then confirm) to avoid noise and wrong captures.

### Plan (approved)
- Author the protocol once in `install/adapters/_protocol.md`.
- Slim every per-agent adapter to a header; `install.sh` composes header +
  protocol via a new `mm_compose`.
- Document the protocol in `SKILL.md` (new section 6) and renumber subsequent
  sections.
- Re-inject opencode with `--force`.

### Execute
- Added `install/adapters/_protocol.md`.
- Rewrote all 10 adapter files to minimal headers; cursor adapter set
  `alwaysApply: true`.
- `install.sh`: added `mm_compose`; skill/rules/agents injection now emits the
  composed body.
- `SKILL.md`: inserted section 6 (Memory protocol), renumbered 7-10.
- Reinstalled source; re-injected opencode (`--force`).

### Review
- `bash -n install.sh` passes; `--dry-run` shows header + protocol composed with
  placeholders resolved for every agent.
- opencode `~/.config/opencode/AGENTS.md` now carries the full protocol block
  (idempotent markers intact, CodeGraph block untouched).
- No emoji in any changed file.

## 5. Entry: self-contained skill under ~/.agents/skills/ (2026-07-15)

### Research
- User enabled Trae's "`.agents` skills directory" setting. Confirmed
  `~/.agents/skills/` is this machine's shared skills dir (28 skills, each a
  self-contained `<name>/SKILL.md` folder; pi and the npx-skills ecosystem read
  it). Trae scans this directory; `.skill-lock.json` is another manager's
  registry and is not consulted for discovery.

### Innovate
- Two-location model (source at `~/.agent-memo-vault-skill/` + per-agent copies)
  vs single self-contained folder under `~/.agents/skills/memovault/`. Chose the
  latter: it is the idiom (matches byted-ark / lark skills), removes an
  indirection, and is auto-discovered by pi/Trae.

### Plan (approved)
- Canonical skill home becomes `~/.agents/skills/memovault/` (SKILL.md + scripts
  + templates + docs). Drop `~/.agent-memo-vault-skill/`.
- `pi` and `trae` become `native` kind: `--agent pi`/`--agent trae` just installs
  the source here (auto-discovered); no stub. Other agents keep pointer
  stubs/blocks that now reference `~/.agents/skills/memovault/SKILL.md`.
- Vault data `~/.agent-memo-vault/` and env `AGENT_MEMO_VAULT` unchanged.
- Bump version 0.1.0 -> 0.2.0.

### Execute
- Bulk path replace `.agent-memo-vault-skill` -> `.agents/skills/memovault` in
  README, SKILL, AGENTS, INSTALL, install.sh (RIPER historical entries left
  intact).
- install.sh: added `native` kind branch in `mm_inject_one`.
- targets.sh: `pi|trae` -> native; merged path; removed the bogus `~/.trae/rules`
  entry.
- docs/INSTALL.md: table + notes updated for native pi/trae and the skills home.
- Version bumped to 0.2.0.

### Review
- `bash -n` passes; `--dry-run --all` shows native (pi/trae) and stubs (others).
- Migrated the live machine: reinstalled source to the new path, re-injected
  opencode (`--force`) to repoint its block, removed the old source dir.
- preflight and search verified from the new helper path.

## 6. Entry: install.sh --verify (2026-07-16)

### Research
- User found memovault listed under several agents but `~/.agent-memo-vault/`
  had no notes. Helper preflight/new/search worked; always-on adapter injection
  was missing for Cursor (`~/.cursor/rules/memovault.mdc` absent) and most
  other agents (only opencode had the protocol block).
- Root cause: skill discovery (`~/.agents/skills/memovault`) is not always-on;
  capture also stays propose-then-confirm unless the user says remember/记一下.

### Innovate
- One-off reinstall vs lasting check. Chose both: re-ran `--all --force` on the
  machine, and add `--verify` so incomplete injection is visible next time.
- Keep verify read-only and exit non-zero on failure.

### Plan (approved via user "执行")
- Add `install.sh --verify` (optional `--agent`); check source, helper, vault
  scaffold, and each agent's Memory protocol injection (Cursor also requires
  `alwaysApply: true`).
- Document in `docs/INSTALL.md` section 6; record here.

### Execute
- `install/install.sh`: `--verify`, `mm_verify` / `mm_verify_agent`.
- `docs/INSTALL.md`: verify section clarifies discovery vs always-on.
- Post-install next-steps line points at `--verify`.

### Review
- `bash -n install/install.sh` passes; `--verify` reports OK after `--all --force`.

## 7. Entry: MM_FORCE_FS headless mode (2026-07-28)

### Research
- User reported that invoking the skill opens the Obsidian GUI window, which is
  undesirable for silent agent runs. Asked whether the Obsidian CLI has a headless
  mode.
- Re-read `scripts/lib/cli.sh`, `scripts/memovault.sh`, `docs/ARCHITECTURE.md`,
  `docs/CLI-REFERENCE.md`, `SKILL.md`.
- Probed the live machine: `command -v obsidian` resolves to
  `/Applications/Obsidian.app/Contents/MacOS/obsidian` (the GUI app binary, not a
  real `obsidian-cli`); `obsidian version` hangs and launches the GUI, timing out
  after 30s. The official CLI bundle (`obsidian-cli`) is absent under
  `/Applications/Obsidian.app/Contents/MacOS/`.
- Confirmed the official Obsidian CLI has no headless mode: it is an IPC client to
  the running desktop app. No flag or env var exists to run it without the GUI.
- Confirmed the skill had no force-fs switch: `mmcli_detect` (cli.sh:63-71) always
  probed the binary + app, with no env var override.

### Innovate
- Option A: add a force-fs env var so the probe is skipped entirely (chosen). The
  fs layer already implements every subcommand; tradeoff is approximate backlinks
  and non-link-safe move/rename.
- Option B: correctly install the real `obsidian-cli` binary via symlink. Rejected
  as the primary fix because the binary was absent from the installed app bundle
  and it still requires the GUI app to be running (no true headless).
- Option C: accept the GUI must be open. Rejected; the user explicitly wants to
  avoid window launches.
- Naming: `MM_FORCE_FS` (matches the internal `MM_MODE`/`MM_` convention, short,
  explicit) vs `AGENT_MEMO_FORCE_FS` (matches the public `AGENT_MEMO_VAULT`
  namespace). Chose `MM_FORCE_FS` since it directly controls internal mode
  detection and preflight already surfaces `MM_MODE` to users.

### Plan (approved via user "按照方案A来做计划并落地")
- `scripts/lib/cli.sh`: `mmcli_detect` checks `MM_FORCE_FS=1` first; if set,
  short-circuits to fs mode, sets a new `MM_FORCED=1` flag, skips binary location
  and app probe so the GUI never launches.
- `scripts/memovault.sh`: `mm_preflight` adds `forced=` field and a hint line for
  forced mode.
- `SKILL.md`: document `MM_FORCE_FS` in sections 1, 2, 8.
- `docs/ARCHITECTURE.md`: update section 4 (mode detection) with the short-circuit
  step and the headless caveat.
- `docs/CLI-REFERENCE.md`: add a headless bullet to Prerequisites.
- `docs/RIPER.md`: record this entry.
- `VERSION`: bump 0.2.0 -> 0.2.1.

### Execute
- `scripts/lib/cli.sh`: added the `MM_FORCE_FS` short-circuit at the top of
  `mmcli_detect`; sets `MM_FORCED`, `MM_OBSIDIAN=""`, `MM_APP_RUNNING=0`,
  `MM_MODE=fs`.
- `scripts/memovault.sh`: `mm_preflight` prints `forced=` and a dedicated hint
  when forced.
- `SKILL.md`: added env export in section 1, preflight note in section 2, forced
  mode paragraph in section 8.
- `docs/ARCHITECTURE.md`: rewrote section 4 detection order with the short-circuit
  as step 1 and the forced= line in the example.
- `docs/CLI-REFERENCE.md`: added the headless bullet to Prerequisites.
- This entry recorded; `VERSION` bumped.

### Review
- `bash -n scripts/memovault.sh` and `bash -n scripts/lib/cli.sh` pass.
- `MM_FORCE_FS=1 scripts/memovault.sh preflight` reports `mode=fs ... forced=1`
  instantly without launching the GUI, confirming the headless path works.
- Without the env var, behavior is unchanged (probe runs as before).
- Naming contract (AGENTS.md section 2) upheld: new env var `MM_FORCE_FS` and new
  global `MM_FORCED` follow the `MM_` internal convention; no public namespace
  collision. No emoji added to any file.

## 8. Entry: upgrade subcommand and self-update (2026-07-29)

### Research
- Re-read `scripts/memovault.sh` (`mm_resolve_dev_repo`, `mm_check_update`,
  `mm_cmd_upgrade`, the dispatch `upgrade)` case, and the update hint in
  `mm_preflight`) and `install/install.sh` (`mm_resolve_dev_repo`,
  `mm_version_of`, `mm_vercmp`, `mm_upgrade`, the `--upgrade`/`--no-pull` flags,
  and the `.source-origin` write in `mm_install_source`).
- Confirmed the code was already complete and verified end-to-end in a prior
  session (0.2.0 -> 0.2.1 upgrade succeeded on this machine; all 10 agent stubs
  re-injected; `preflight` then showed no update hint). Only documentation and the
  version bump remained.
- Verified the exact runtime strings so the docs stay accurate: the preflight
  hint is emitted as `printf 'hint: %s (run: memovault upgrade)\n'` where `%s` is
  `update-available <installed> <dev>`, so the real line reads
  `hint: update-available <installed> <dev> (run: memovault upgrade)`.

### Innovate
- Version source: a remote/npm registry vs the local dev repo. Chose the dev
  repo as the single source of truth (no network dependency, matches the skill's
  pure local design). Auto-detected from `.source-origin`, overridable via
  `MEMOVAULT_DEV_REPO`.
- Trigger: fully automatic upgrade vs an explicit `upgrade` plus a non-blocking
  `preflight` hint. Chose the explicit form; `preflight` surfaces availability
  but never mutates state.
- Git: always pull vs optional pull vs no git. Chose optional `git pull
  --ff-only`, skippable with `--no-pull`; the installer never depends on git and
  falls back to local files if it is absent or the pull fails.
- Naming: the new public env var uses the `MEMOVAULT_DEV_REPO` prefix (matches the
  skill name, consistent with `AGENT_MEMO_VAULT`); new helpers/globals keep the
  lowercase `mm_` internal convention (`mm_version_of`, `mm_vercmp`,
  `mm_resolve_dev_repo`, `mm_check_update`, `mm_cmd_upgrade`, `mm_upgrade`).

### Plan (approved)
- Document the upgrade in `SKILL.md` section 2 (Preflight) and bump the
  frontmatter `version: 0.2.1` -> `0.3.0` (a feature add, not just a fix).
- Bump `VERSION` `0.2.1` -> `0.3.0`.
- Add an "Upgrade" section to `docs/INSTALL.md`.
- Add an "Upgrade flow" section to `docs/ARCHITECTURE.md`.
- Record this entry.
- Final review: `bash -n` on both scripts, emoji scan, naming-contract check.

### Execute
- `SKILL.md`: added the "Update and upgrade" subsection in section 2; bumped
  the frontmatter to 0.3.0.
- `VERSION`: bumped to 0.3.0.
- `docs/INSTALL.md`: added section 7 (Upgrade); renumbered Uninstall to 8.
- `docs/ARCHITECTURE.md`: added section 9 (Upgrade flow); renumbered Extension
  points to 10.
- This entry recorded.

### Review
- `bash -n scripts/memovault.sh` and `bash -n install/install.sh` both pass.
- Emoji scan across `*.md`/`*.sh`/`*.json` in the repo: none found.
- Naming contract (AGENTS.md section 2) upheld: new public env var
  `MEMOVAULT_DEV_REPO` and all new internal helpers/globals follow their
  respective conventions; no namespace collision. No emoji in any changed file.
- Upgrade never writes outside the skill source dir and never touches
  `$AGENT_MEMO_VAULT` data.

## 9. Entry: persistent headless via env.sh + --force-fs (2026-07-29)

### Research
- User reported that opencode invoking the skill still popped the Obsidian GUI.
- Re-read `scripts/memovault.sh` (startup resolves `MM_SOURCE`, sources
  `lib/*.sh`, then runs `mmcli_detect`) and `install/install.sh` (`mm_write_env`).
  Root cause confirmed: the helper never sourced `env.sh`; `env.sh` only set
  `AGENT_MEMO_VAULT` (not `MM_FORCE_FS`); and no caller on the opencode path
  exports `MM_FORCE_FS`. So `mmcli_detect` ran the full probe. On this host
  `obsidian` is the GUI app binary, so the functional probe (`obsidian version`,
  backgrounded) itself launched the GUI. There was no persistent,
  caller-independent headless switch.

### Innovate
- Where to anchor headless: per-call env export (fragile; agents forget) vs the
  user's shell rc (opencode may spawn non-login shells, so unreliable) vs the
  helper sourcing its own config (robust; applies to every caller). Chose the
  last.
- Default: opt-in `--force-fs` (chosen) vs inverting to headless-by-default.
  Opt-in preserves cli mode for users with a real `obsidian-cli`; headless stays
  a per-machine preference. User approved option A.
- Durability: `mm_write_env` overwrites `env.sh` on every install/upgrade, so a
  hand-edited `MM_FORCE_FS` line would be wiped. Therefore the installer must own
  the line via a flag.

### Plan (approved via user "A")
- `scripts/memovault.sh`: source `$MM_SOURCE/env.sh` at startup, before
  `MM_VAULT` resolution and `mmcli_detect`.
- `install/install.sh`: add `FORCE_FS=0` init, a `--force-fs` flag (usage + arg
  parse), and have `mm_write_env` append
  `export MM_FORCE_FS="${MM_FORCE_FS:-1}"` when set.
- Bump `VERSION` 0.3.0 -> 0.3.1; document in SKILL.md, INSTALL.md, ARCHITECTURE.md.
- Apply on this machine via `install.sh --upgrade --force-fs --no-pull`.
- Test: simulate the opencode path (clean env, no `MM_FORCE_FS`) and confirm
  `preflight` reports `forced=1` with no probe / no GUI.

### Execute
- `scripts/memovault.sh`: added the `env.sh` source line right after `MM_SOURCE`.
- `install/install.sh`: `FORCE_FS=0` init; `--force-fs` in usage and arg parsing;
  `mm_write_env` conditionally appends the `MM_FORCE_FS` export via a quoted
  heredoc (no expansion ambiguity).
- `VERSION` -> 0.3.1; SKILL.md section 1 note + frontmatter; INSTALL.md sections
  3 and 4; ARCHITECTURE.md section 3.
- Applied on this machine: installed copy 0.3.0 -> 0.3.1; `env.sh` now carries
  `export MM_FORCE_FS="${MM_FORCE_FS:-1}"`; all 10 agent stubs re-injected.
- This entry recorded.

### Review
- `bash -n` passes on both `scripts/memovault.sh` and `install/install.sh`.
- Temp-dir install test: `--force-fs` writes
  `export MM_FORCE_FS="${MM_FORCE_FS:-1}"` into `env.sh`; without `--force-fs`
  the line is absent (backward compatible; hosts with a real CLI keep probe
  behavior).
- opencode-path simulation (`env -u MM_FORCE_FS ... preflight`): reports
  `mode=fs ... forced=1` with `bin=` empty in 0.74s, proving the probe never ran
  and the GUI cannot launch. The fix comes from the helper sourcing `env.sh`,
  not from inherited env.
- Override semantics verified without triggering the probe: default (unset) -> 1,
  caller `MM_FORCE_FS=0` -> 0, caller `MM_FORCE_FS=1` -> 1. A caller can opt back
  into CLI probing per invocation.
- Naming contract (AGENTS.md section 2) upheld: no new public env var (`MM_FORCE_FS`
  is from entry 7); the installer-local `FORCE_FS` follows the existing uppercase
  convention (`FORCE`, `DRY_RUN`, `NO_PULL`); `--force-fs` is distinct from
  `--force`. No emoji in any changed file.

## 10. Entry: layered recall + distill provenance + skill notes (2026-08-03)

### Research
- Read [TencentDB Agent Memory README_CN](https://github.com/TencentCloud/TencentDB-Agent-Memory/blob/feat/server_team/README_CN.md)
  (feat/server_team): four asset types (Chat Memory / Skill / Wiki / CodeGraph),
  L0→L1→L2→L3 pyramid, recall budgets (count/char/timeout), progressive
  disclosure, evidence drill-down, Agent Loadout, Memory Proxy injection.
- Compared to MemoVault: local Obsidian + bash; `domain` + `heat`; always-on
  recall = one `search` then optional `read`; capture = propose-then-confirm;
  vector search reserved; no daemon / no ACL / no proxy (by design).
- User asked for a RIPER plan covering the three highest-fit practices only:
  (1) recall budget + heat/layer priority, (2) distill + provenance, (3) skill
  note contract. No code until this plan is approved.

### Innovate
- Layer model: new L0–L3 folders vs optional `kind` frontmatter mapped onto the
  existing vault layout. Chose optional `kind` (`raw` | `atom` | `scenario` |
  `persona` | `skill`) plus existing `heat` / `daily/` / `brain/<domain>/`.
  Avoids a second taxonomy tree and stays searchable via frontmatter.
- Recall budget: helper-enforced hard caps vs protocol-only limits. Chose
  protocol-only for this entry (agents already own recall); optionally pass
  `search --limit N`. A later entry may add `search --prefer-heat` if needed.
- Provenance: body-only `[[wikilinks]]` vs frontmatter `sources: []` plus
  wikilinks. Chose both: `sources` for machine scan, `[[links]]` for the graph.
- Skill assets: separate skill-manager product vs vault notes under
  `domain: skills` with `kind: skill`. Chose vault notes + `templates/skill.md`
  so SOP lives next to related knowledge without leaving the FS skill model.
- Explicitly out of scope: Memory Proxy, team ACL/Hub, async LLM distill
  pipeline, CodeGraph inside memovault, per-agent loadout files, vector search
  (still reserved in DEVELOPMENT.md).

### Plan (approved via user "批准")

**Goal:** teach agents to recall less but better, distill raw captures into
linked structured notes, and capture reusable SOPs as first-class skill notes
— without changing the pure-local bash/Obsidian identity.

**Version:** bump `0.3.1` -> `0.4.0` (protocol + classification feature).

**Non-goals for this entry:** new daemon, vector index, loadout files, ingest
subcommand, helper changes beyond optional `new` flags and template wiring.

#### A. Classification contract (`docs/CLASSIFICATION.md`)

Add section "Memory kinds (optional frontmatter)":

| `kind` | Maps to Tencent layer | Typical home | Default heat |
|---|---|---|---|
| `raw` | L0 | `daily/` or `brain/inbox/` | seedling |
| `atom` | L1 | `brain/<domain>/` short fact/decision | seedling |
| `scenario` | L2 | project/scene notes + MOCs | growing |
| `persona` | L3 | rare preference/constraint notes | evergreen |
| `skill` | Skill asset | `brain/skills/` | growing |

Rules:
- `kind` is optional; omit = treat as ordinary domain note (today's behavior).
- `sources:` optional YAML list of note titles or vault-relative paths that
  evidence this note (required when distilling from raw/daily).
- Heat promotion heuristics unchanged; distill may *suggest* `promote` when an
  atom gains backlinks.

Update frontmatter example in CLASSIFICATION.md and `templates/note.md`:

```yaml
---
title: Human Readable Title
domain: engineering
kind: atom          # optional
tags: [tag-a]
heat: seedling
aliases: []
sources: []         # optional; fill when distilled
created: YYYY-MM-DD
updated: YYYY-MM-DD
---
```

#### B. Skill note template (`templates/skill.md`)

New template with fixed body sections (plain English headings, no emoji):

```markdown
---
title: {{title}}
domain: skills
kind: skill
tags: [skill]
heat: growing
aliases: []
sources: []
created: {{date}}
updated: {{date}}
---

# {{title}}

## Trigger
When to use this skill (boundaries; when NOT to use it).

## Steps
1. ...

## Verify
How to know it worked.

## Related
- [[related note]]
```

Installer already copies templates into the vault scaffold; extend
`mm_scaffold_vault` to include `skill` if not already looping all templates
(today loops `note daily moc` — add `skill`).

#### C. Memory protocol — recall budget (`SKILL.md` §6 + `_protocol.md`)

Replace the thin recall bullets with:

1. One `search "<narrow keywords>"` per task (prefer `--limit 10` or tighter).
2. Rank hits mentally: prefer `heat: evergreen` then `growing`; prefer
   `kind: persona|scenario|skill|atom` over `raw` / pure `daily/` noise.
3. Read at most **3** notes per task (usually 1). Progressive disclosure:
   titles/snippets first, full `read` only if relevant.
4. If nothing useful, skip silently.
5. Cite used vault notes in the answer when they materially affect it.

#### D. Memory protocol — distill + provenance (`SKILL.md` + `_protocol.md`)

New subsection after Capture:

- Raw capture (daily line or `kind: raw` / inbox) is L0 evidence, not the end
  state.
- When durable knowledge appears, prefer creating/updating an `atom` or
  `scenario` note and set `sources: ["Daily 2026-08-03"]` (or titles) **and**
  body `[[wikilinks]]` back to the raw note.
- After distill, offer to leave a one-line pointer on the daily note linking to
  the new atom.
- Never delete raw evidence without explicit user consent.
- Persona notes (`kind: persona`) are rare; only for stable preferences /
  hard constraints; start `heat: evergreen` only with user confirmation
  (otherwise seedling then suggest promote).

#### E. Memory protocol — skill capture

When the turn produced a reusable SOP (how-to that would save future turns):
- Propose: `skills/<Title>` with `kind: skill`, or on explicit remember phrases
  write immediately.
- Use `templates/skill.md` structure (Trigger / Steps / Verify / Related).
- Link related domain atoms/scenarios with `[[wikilinks]]`.

#### F. Helper (minimal)

- `scripts/lib/fs.sh` `mmfs_new`: emit `sources: []`; accept optional kind
  argument (5th param or parse `--kind` in `memovault.sh` dispatch for `new`).
- CLI path: after create, `property:set` for `kind` / ensure `sources` if easy;
  if CLI create ignores unknown props, fs write remains source of truth for new
  notes in fs mode; in cli mode set properties after create.
- Prefer: `"$MM" new <domain> "<Title>" [--tags a,b] [--kind atom] [--body "..."]`
- No new subcommands (`by-kind`, `distill`) in this entry — agent uses
  `search` / `read` / `append` / `promote`.

#### G. Docs and install

- `docs/ARCHITECTURE.md`: short "Layered memory (protocol)" note pointing at
  CLASSIFICATION kinds; no new runtime layer.
- `docs/DEVELOPMENT.md`: note that vector search remains phase 2; kinds are
  orthogonal.
- `docs/RIPER.md`: this entry (Execute/Review filled after approval).
- `VERSION` + `SKILL.md` frontmatter `version: 0.4.0`.
- After Execute: `./install/install.sh --upgrade --force-fs --no-pull` (or
  equivalent on this machine) and `./install/install.sh --all --force` so
  `_protocol.md` changes reach agents; then `--verify`.

#### H. Review checklist

- `bash -n` on touched scripts.
- No emoji in any changed file.
- Naming contract: no new public env vars; `kind` / `sources` are vault
  frontmatter only.
- Manual: `new skills "Example SOP" --kind skill`, confirm frontmatter; protocol
  text present in installed `~/.cursor/rules/memovault.mdc` and Claude stub.
- Confirm `templates/skill.md` exists under skill source and vault scaffold.

**Approval gate:** do not Execute until the user explicitly approves this plan
(possibly with edits to budgets, kind enum, or whether `--kind` lands in helper
vs protocol-only).

### Execute
- `docs/CLASSIFICATION.md`: frontmatter `kind`/`sources`; new Memory kinds
  section; renumbered later sections; daily distill note; `skills` domain.
- `templates/note.md`: added optional `kind` and `sources: []`.
- `templates/skill.md`: new skill SOP template.
- `SKILL.md`: version 0.4.0; hard rules for kind; classification + protocol
  (recall budget, distill, skill capture); `new --kind` in ops reference.
- `install/adapters/_protocol.md`: aligned with SKILL protocol sections 1-6.
- `scripts/lib/fs.sh` `mmfs_new`: optional kind, `sources: []`, skill heat
  growing.
- `scripts/memovault.sh`: `new --kind`; usage updated.
- `install/install.sh`: scaffold copies `skill` template.
- `docs/ARCHITECTURE.md` section 10 layered memory; extension points -> 11.
- `docs/DEVELOPMENT.md`: kinds orthogonal to vector phase.
- `VERSION` -> 0.4.0.

### Review
- `bash -n` passes on `scripts/memovault.sh`, `scripts/lib/fs.sh`,
  `install/install.sh`.
- `new skills "..." --kind skill` writes `kind: skill`, `heat: growing`,
  `sources: []`. `new ... --kind atom` writes `kind: atom`, `heat: seedling`.
- `./install/install.sh --upgrade --force-fs --no-pull --all --force`:
  0.3.1 -> 0.4.0; `--verify` OK for all agents.
- Cursor/Claude injected protocol contains recall budget, distill, and skill
  capture sections. Vault scaffold includes `templates/skill.md`.
- No emoji. Naming contract: no new public env vars; `kind`/`sources` are vault
  frontmatter only.

## 11. Entry: fs daily note resolution for distill provenance (2026-08-03)

### Research
- Self-test of MemoVault 0.4.0 layered memory: distill trial wrote
  `[[2026-08-03]]` and `sources: [2026-08-03]`, plus a daily pointer to the
  atom. File writes succeeded; graph partially worked.
- Root cause in `scripts/lib/fs.sh`:
  - `mmfs_find_note` / `mmfs_locate` (title form) only search `brain/`.
  - `mmfs_unresolved` only treats a target as resolved if `brain/**/$target.md`
    exists.
  - `mmfs_graph` only scans `brain/**/*.md` for outgoing `[[links]]`, so links
    *from* daily notes are invisible to orphans/unresolved edge building.
  - `mmfs_backlinks` already rg's the whole `$MM_VAULT`, so daily→atom backlinks
    can appear while `unresolved` still lists `2026-08-03`.
  - `read "2026-08-03"` fails; `read "daily/2026-08-03.md"` works (path form).
  - Daily files are created with frontmatter `created:` only (no `title:`);
    filename stem is the natural Obsidian daily title.
- Protocol (Entry 10) requires distill to wikilink back to raw/daily evidence.
  That contract is broken under forced fs mode (this machine's default).

### Innovate
- A) Protocol-only: mandate `[[daily/YYYY-MM-DD]]` path wikilinks. Rejected as
  sole fix — Obsidian-native daily links are `[[YYYY-MM-DD]]`, and agents will
  keep emitting date titles.
- B) Helper resolves date titles and daily paths; unresolved/graph include
  `daily/`. Chosen. Matches Obsidian expectations and Entry 10 distill text.
- C) Move dailies under `brain/daily/`. Rejected — breaks existing vault layout
  and Obsidian daily-notes convention (`daily/` at vault root).
- Scope: fs layer + daily template/frontmatter + short protocol clarification.
  No cli-mode changes beyond docs (cli unresolved is Obsidian-native).

### Plan (approved via user "批准")

**Goal:** Make `[[YYYY-MM-DD]]` (and `daily/YYYY-MM-DD.md`) first-class in fs
mode so distill provenance closes the loop.

**Version:** bump `0.4.0` -> `0.4.1` (bugfix).

#### A. `scripts/lib/fs.sh`

1. **`mmfs_find_note`**: after brain search, if
   `$MM_VAULT/daily/$title.md` exists, print it. Prefer brain on name collision
   (unlikely for ISO dates).
2. **`mmfs_locate`**: keep existing absolute / vault-relative path handling
   (already covers `daily/YYYY-MM-DD.md`). Optionally normalize bare
   `daily/YYYY-MM-DD` (no `.md`) to the file if present — nice-to-have in same
   change if cheap.
3. **`mmfs_graph`**: scan both `brain/` and `daily/` for outgoing `[[links]]`.
4. **`mmfs_unresolved`**: a target is resolved if any of:
   - `brain/**/$target.md` exists, or
   - `daily/$target.md` exists, or
   - `$MM_VAULT/$target` or `$MM_VAULT/$target.md` exists (path-style links).
5. **`mmfs_daily` / create path**: when creating a new daily file, write
   `title: YYYY-MM-DD` in frontmatter (keep `created:`). Do not bulk-rewrite
   historical dailies in this entry.

#### B. Templates / docs / protocol

- `templates/daily.md`: add `title: {{date}}`.
- `docs/CLASSIFICATION.md` daily section: canonical distill link is
  `[[YYYY-MM-DD]]`; path form `daily/YYYY-MM-DD.md` also works with `read`/
  `locate`.
- `SKILL.md` distill bullet: same one-line clarification.
- `_protocol.md` distill bullet: same.
- `docs/ARCHITECTURE.md` fs graph/unresolved row: note daily is included.
- `docs/RIPER.md`: this entry; Execute/Review after approval.

#### C. Live vault hygiene (this machine, as part of Review)

- Ensure `daily/2026-08-03.md` is no longer listed by `unresolved` for target
  `2026-08-03`.
- `read "2026-08-03"` returns the daily note.
- Trial atom `MemoVault distill trial atom` remains valid evidence (optional:
  add `title` to that daily's frontmatter by hand if missing).

#### D. Out of scope

- Migrating all historical daily frontmatter.
- Changing orphans to list daily files as candidates.
- cli-mode Obsidian unresolved behavior.
- Auto-rewrite of existing `[[daily/...]]` path links.

#### E. Review checklist

- `bash -n scripts/lib/fs.sh`
- `read "2026-08-03"` / `unresolved` no longer reports that date when the file
  exists
- Brain-only unresolved targets still reported
- No emoji; VERSION 0.4.1; `install.sh --upgrade --force-fs --no-pull` (+
  reinject if protocol text changed)

### Execute
- `scripts/lib/fs.sh`: `mmfs_find_note` checks `daily/`; `mmfs_locate` accepts
  vault-relative paths without `.md`; `mmfs_graph` scans brain+daily;
  `mmfs_target_exists` + `mmfs_unresolved`; new dailies get `title:`.
- `templates/daily.md`: `title: {{date}}`.
- `docs/CLASSIFICATION.md`, `SKILL.md`, `_protocol.md`, `ARCHITECTURE.md`
  updated for canonical `[[YYYY-MM-DD]]`.
- `VERSION` / SKILL frontmatter -> 0.4.1.

### Review
- `bash -n scripts/lib/fs.sh` passes.
- `read "2026-08-03"` and `read "daily/2026-08-03"` both return the daily note.
- `unresolved` no longer lists `2026-08-03`; remaining hits are pre-existing
  non-daily targets.
- `orphans` no longer lists `MemoVault distill trial atom` (daily outgoing link
  now in graph); `backlinks` shows `daily/2026-08-03.md`.
- Upgraded this machine 0.4.0 -> 0.4.1 with `--force-fs --no-pull --all --force`;
  protocol stubs mention canonical `[[YYYY-MM-DD]]`.
- No emoji; no new public env vars.

### 2026-08-03 - 端到端测试（hybrid harness + agentic skill）
- Research: 确认无既有测试；helper 命令面与 cli 注册依赖；规格见 docs/superpowers/specs/2026-08-03-e2e-testing-design.md
- Innovate: 纯 skill / 纯 bash / 混合 → 选混合；隔离 vault + 临时注册满足双模式
- Plan: docs/superpowers/plans/2026-08-03-e2e-testing.md（已批准）
- Execute: scripts/e2e/* + skills/testing-memovault/SKILL.md + DEVELOPMENT/RIPER 指针
- Review: FS 阶段 35/35 通过；CLI 阶段因 Obsidian 未运行于 preflight 失败（`./scripts/e2e/run.sh` exit 1）；另：当 Obsidian 运行但 vault 未在 GUI 打开时，`cli rename updated wikilink` 仍可能失败（Obsidian CLI 产品行为）；生产 vault 无 E2E STEM 污染；完整双模式需在 Obsidian 运行时再验收

## 12. Entry: 纯 shell 运行时与跨平台（2026-08-04 / 05）

### Research
- 用户提出：MemoVault 在「Obsidian CLI 优先 + fs 回退」双运行时下，CLI 探测会
  误启 GUI、跨平台不一致、e2e 双模式门禁在无头环境永远红。要求改为纯 shell 运行时。
- 读 `scripts/memovault.sh`、`scripts/lib/cli.sh`、`scripts/lib/fs.sh`、
  `scripts/lib/classify.sh`、`install/install.sh`、`scripts/e2e/*`、`SKILL.md`、
  `docs/ARCHITECTURE.md`、`docs/INSTALL.md`、`docs/CLI-REFERENCE.md`、
  `docs/DEVELOPMENT.md`、`docs/RIPER.md`、`README.md`、`README_CN.md`、
  `install/adapters/_protocol.md`、`docs/superpowers/specs/2026-08-03-e2e-testing-design.md`。
- 外部事实：Obsidian CLI 是有头 IPC 客户端，无 headless 模式；`obsidian` 在 macOS
  常解析到 GUI 二进制；Windows 无原生 bash 业务栈，WSL2 是唯一可行路径。
- 旧 `MM_FORCE_FS` 已被多个 env.sh / e2e harness 引用；废弃需保留兼容。

### Innovate
- 运行时：A 完全替换 CLI（仅强化 fs/shell） / B 保留双轨并加 headless / C 重新
  设计 CLI 调用层。选 A：消除模式探测与 GUI 风险，单一实现可跨平台。
- wikilink 改写：A 在 fs 层新写 `lib/rewrite.sh` / B 仅文档警告 / C 依赖 Obsidian。
  选 A：让 `rename` 在纯 shell 下也链接安全，闭合 distill/图谱闭环。
- Windows：A WSL2 跑同一套 bash / B 维护原生 `.ps1` / C 不支持。选 A：业务逻辑
  单一来源；不扩范围。
- `MM_FORCE_FS`：A 立即删 / B 保留并忽略 + stderr 废弃提示 / C 仍生效。选 B：
  旧 env.sh / e2e 不破，提示用户清理。
- `--register-vault`：A 删 / B 改为可选人用浏览用途。选 B：保留 Obsidian 浏览
  价值，但 helper 永不要求。
- `preflight` 输出：A 干净 `runtime=shell` / B 保留 `mode=fs forced=0` 过渡字段。
  选 B：旧 agent stub 解析旧行不破；0.6.0 再删过渡字段。
- e2e 门禁：A 单阶段 shell / B 保留双模式 + shell 优先。选 A：无头可绿、官方
  门禁可复现。
- 代码块改写：A 完整 AST / B 简单 fence 跳过 / C 不处理。选 B：覆盖常见正文，
  文档标明局限（行内代码 `[[...]]` v1 可误改）。
- aliases：A v1 不参与 rename 匹配 / B 读 frontmatter `aliases` 参与匹配。选 B：
 闭合「`[[Short Name]]` 在 rename 后失效」的洞。

### Plan (approved via user "批准")
- 规格：`docs/superpowers/specs/2026-08-04-shell-only-runtime-design.md`（已批准）。
- 计划：`docs/superpowers/plans/2026-08-04-shell-only-runtime.md`，分 5 任务：
  1) `rewrite.sh` + 挂到 `mmfs_rename`；2) 删 `cli.sh`、新 `preflight`、忽略
  `MM_FORCE_FS`；3) e2e 单阶段 + link 断言；4) `0.5.0` / `--force-fs` no-op /
  register 文案；5) 文档 + WSL 说明。
- 版本：`0.4.1` -> `0.5.0`（breaking）。
- 平台：macOS / Linux 官方；Windows 仅 WSL2；不维护原生 PowerShell。
- 命名合同不变；无 emoji；`set -uo pipefail`；禁 `sed -i`。

### Execute
- Task 1：新建 `scripts/lib/rewrite.sh`（fence 跳过、aliases 参与匹配、精确匹配
  `|` 前 target、mktemp + mv）；`scripts/lib/fs.sh` `mmfs_rename` 在 `mv` 后调用
  改写并更新目标 `title:`；日志改为 `renamed: ... (wikilinks updated: N files)`。
- Task 2：删 `scripts/lib/cli.sh`；`scripts/memovault.sh` 去掉 `. cli.sh`、
  `mmcli_detect`、所有 cli 分支；`mm_preflight` 改为
  `runtime=shell mode=fs vault=... search=rg|grep forced=0`；`MM_FORCE_FS=1`
  时打废弃提示并忽略；`scripts/lib/classify.sh` `mm_promote` 只走 `mmfs_set_prop`。
- Task 3：`scripts/e2e/run.sh` 单阶段；删 `--cli-only`、`register.sh`；
  `--fs-only` 保留为 no-op 别名；`01-preflight.sh` 断言 `runtime=shell`；
  `05-organize.sh` rename 后断言源笔记正文含新标题（旧 cli-only 红条件转绿）；
  `skills/testing-memovault/SKILL.md` 去掉双模式前置、报告改 `shell: PASS|FAIL`。
- Task 4：`VERSION` / `SKILL.md` frontmatter -> `0.5.0`；`install/install.sh`
  `--force-fs` no-op + stderr 废弃提示；`--register-vault` 文案改为可选人用浏览。
- Task 5：`README.md` / `README_CN.md` 删双运行时叙述、改 shell-only、加 WSL、
  版本 0.5.0；`AGENTS.md` 项目身份与分层图改单 shell；`docs/ARCHITECTURE.md`
  重写为单 shell 层；`docs/INSTALL.md` register 可选、force-fs 废弃、删「必须启
  Obsidian」；`docs/DEVELOPMENT.md` e2e 指针改单阶段；`docs/CLI-REFERENCE.md`
  文首声明非运行时依赖；`install/adapters/_protocol.md` 修 cli/fs 提及；
  `SKILL.md` 正文 cli/fs 双模式段改为 shell-only；`docs/superpowers/specs/
  2026-08-03-e2e-testing-design.md` 文首加 superseded 说明指向 2026-08-04 §8；
  本条目追加 RIPER。

### Review
- `bash -n scripts/memovault.sh scripts/lib/*.sh scripts/e2e/*.sh
  scripts/e2e/lib/*.sh scripts/e2e/suites/*.sh`：全部通过。
- `./scripts/e2e/run.sh`：单阶段 shell exit 0；含 `rename updated wikilink`
  PASS（旧 cli-only 红条件现为官方绿条件）。
- `preflight` 在无 Obsidian 主机输出 `runtime=shell mode=fs vault=...
  search=rg forced=0`，无 `bin=` / `app=`，无 GUI 启动。
- `MM_FORCE_FS=1` 时 helper 打印一次废弃提示并继续；行为与未设置一致。
- 命名合同（AGENTS.md §2）保持；无 emoji；无新公开环境变量；`MM_FORCE_FS`
  废弃保留兼容。
- 文档：README/AGENTS/ARCHITECTURE/INSTALL/DEVELOPMENT/CLI-REFERENCE/SKILL/
  _protocol.md 均无「cli 运行时」叙述；2026-08-03 e2e 规格标注 superseded。
- 已知局限（文档已声明）：行内代码中的 `[[...]]` 在 rename 改写中不被保护；
  `move` 不改 basename 故不触发改写（与规格 §5.1 一致）。

## 16. Entry: install.sh curl | bash 双模式远程安装 (2026-08-05)

### Research
- Quick start 要求先 clone 再跑 `./install/install.sh`；希望一行
  `curl <raw install.sh> | bash`。
- `install.sh` 依赖同树 `targets.sh` / adapters / templates，不能单文件自足；
  管道执行时旁路无完整仓库。
- 现有 upgrade 依赖 `.source-origin` 持久 git 树；适合落在
  `~/.cache/memovault/repo`。
- 无参时旧行为只打 usage，导致必须 `bash -s -- --all` 才能传参。

### Innovate
- A：独立 bootstrap.sh + 现有 install.sh。拒：用户要求改当前 install 脚本。
- B：install.sh 一律远程。拒：本地未提交改动无法试装。
- C（选）：install.sh 双模式；无完整树则 sync cache 后 `exec`；有则用工作树。
  无参默认 `--all`，主路径为 `| bash`。

### Plan
- Spec: `docs/superpowers/specs/2026-08-05-remote-install-design.md`
- Plan: `docs/superpowers/plans/2026-08-05-remote-install.md`
- 版本 `0.5.1`

### Execute
- `install/install.sh`：完整树检测、远程 clone/更新、`exec` 重入；无参=`--all`；
  usage / next steps 更新。
- README / README_CN Quick start；`docs/INSTALL.md` 新增 one-line 节并重编号；
  RIPER 本条；`VERSION` / `SKILL.md` -> `0.5.1`。

### Review
- `bash -n install/install.sh`：通过。
- 本地 `./install/install.sh --dry-run --source-only`：走工作树，无 remote: 前缀。
- 模拟 `bash -s -- --source-only < install.sh`（隔离 HOME + 本地 staged
  `MEMOVAULT_REPO_URL`）：clone -> cache -> re-exec；`.source-origin` 指向
  cache；`VERSION` 为 `0.5.1`。
- 模拟 `| bash` 无参：默认注入全部 agent（含 cursor stub）。
- 二次远程：`remote: updating` + re-exec 幂等。
- 命名合同保持；无 emoji；无独立 bootstrap.sh。

## 13. Entry: Memory Loop 0.6.0（2026-08-10）

### Research
- 产品评审：通用性、召回效率、可观测 L0–L2、daily/templates 定位、进化飞轮。
- 规格：`docs/superpowers/specs/2026-08-10-memory-loop-design.md`（已批准）。
- 计划：`docs/superpowers/plans/2026-08-10-memory-loop.md`。

### Innovate
- 选定 Loop + 代理型 L2；daily 退出主叙事；templates 降级可选。
- ledger 用 `.memovault/ledger.log` + `key=value` 行（bash 3.2 友好）。

### Plan (approved)
- P0–P2 同版本 `0.6.0`：search 过滤、`recall`、协议、ledger/cite/health、distill、文档。

### Execute
- `scripts/lib/fs.sh`：search 过滤、`recall`、`distill`、写路径埋点。
- `scripts/lib/obs.sh`：ledger、cite、health/stats、rotate。
- `scripts/memovault.sh`：派发新子命令；usage。
- `install/adapters/_protocol.md` 缩短；`install.sh --verify` 不再要求 templates。
- e2e `06-obs.sh`；文档 / VERSION / SKILL / AGENTS / RIPER。

### Review
- `./scripts/e2e/run.sh`：pass=55 fail=0。
- `bash -n` 相关脚本通过。

## 14. Entry: Memory Loop 验收补丁 0.6.1（2026-08-11）

### Research
- 复盘 0.6.0：L1/L2 语义不完整；e2e 缺过滤/daily/ledger 失败/verify 无 templates；
  本机 upgrade 被 stale `.source-origin`（curl cache 0.5.1）挡住。

### Innovate
- 补指标语义 + 验收门禁 + installer 优先较新 ROOT，不扩功能面。

### Plan (approved via user「接受你的建议」)
1. 本机 upgrade 到仓库版本
2. e2e 补缺口
3. health：domain 计数、provenance_pct、skill_reuse 限 skill、hint 行

### Execute
- `install/install.sh`：`mm_resolve_dev_repo` 在 ROOT VERSION 新于 origin 时优先 ROOT
- `scripts/lib/obs.sh`：domain_*、provenance_pct、hints、skill_reuse 限 kind=skill；cite/read 记 kind
- `scripts/e2e/suites/07-acceptance.sh`；VERSION/SKILL `0.6.1`

### Review
- `./scripts/e2e/run.sh`：pass=69 fail=0

## 15. Entry: 前瞻三主题 0.7.0（2026-08-11）

### Research
- vault 笔记「Agent memory 前瞻调研 2026-08」；对照 0.6.x 缺口：时效、强化/
  去重、第二路检索与可重复 eval。
- 规格：`docs/superpowers/specs/2026-08-11-forward-three-themes-design.md`
  （已批准）。
- 计划：`docs/superpowers/plans/2026-08-11-forward-three-themes.md`。

### Innovate
- 选定：`status`/`supersede`；ledger `feedback` + `suggest`/`dedupe`；recall
  一跳 + RRF；fixture `eval`。明确不做向量 / Neo4j / 自动 promote。

### Plan (approved via user「批准」)
- P0–P2 同版本 `0.7.0`：过滤与 supersede、reinforce+dedupe、RRF+eval、文档。

### Execute
- `scripts/lib/fs.sh`：`mmfs_set_prop` 新字段写入 frontmatter 内；status 过滤；
  `supersede` / `dedupe`；recall 图扩展 + RRF。
- `scripts/lib/obs.sh`：`feedback` / `suggest`；ledger 字段解析支持含空格
  title；`superseded_count`。
- `scripts/lib/eval.sh` + `scripts/e2e/fixtures/eval-memory/`；suite `08-forward`。
- 协议 / CLASSIFICATION / SKILL / README* / AGENTS / VERSION `0.7.0`。

### Review
- `./scripts/e2e/run.sh`：pass=81 fail=0
- `bash -n` 相关脚本通过

## 16. Entry: Upgrade 硬化 0.7.1（2026-08-11）

### Research
- 多次 upgrade 翻车：`install/` 未拷贝、双 resolver、curl cache 陈旧、
  `env.sh` 被 shell `AGENT_MEMO_VAULT` 污染、older 仍继续升级。
- 规格：`docs/superpowers/specs/2026-08-11-upgrade-hardening-design.md`（已批准，选源 B）。

### Innovate
- A 最小补丁 / B 统一内核 / C 大重构 → 选 B。

### Plan (approved via user「批准」)
- `install/lib/resolve.sh`；拷贝 `install/`；env 保留；闸门诚实；suite 09。

### Execute
- `install/lib/resolve.sh`：`mm_pick_upgrade_tree` / `mm_find_installer` /
  `mm_read_env_vault_default`（pick 日志走 stderr）。
- `install/install.sh`：拷贝 install；`--reset-env`；stable vault；older→die。
- `scripts/memovault.sh`：source resolve；upgrade 多路径查找 installer。
- `scripts/e2e/suites/09-upgrade.sh`；VERSION/文档 `0.7.1`。

### Review
- `./scripts/e2e/run.sh`：pass=87 fail=0

## 17. Entry: 可观测指标可信度 + hint 0.7.2（2026-08-13）

### Research
- 现网 `cite_rate` 用 `recall_hits_7d` 作分母，协议「调过 recall」会被读成「召回有用」。
- `recapture_dup` 计入 `op=append`；`mmfs_search` 被 `dedupe` 复用。
- 规格：`docs/superpowers/specs/2026-08-12-observability-metrics-hints-design.md`（2026-08-13 可行性修订）。

### Innovate
- 方案 1 Metrics+Hints；兼容 B 并列新字段；search 用 `MM_SEARCH_OBS` 门控。

### Plan
- `docs/superpowers/plans/2026-08-13-observability-metrics-hints.md`

### Execute
- `event=search` 仅公开 `search` 子命令；`health` 新键与三则 hint；协议 / SKILL / ARCHITECTURE / README* / VERSION `0.7.2`。

### Review
- `./scripts/e2e/run.sh`：pass=114 fail=0

## 18. Entry: 文档对齐 0.7.2 现状（2026-08-14）

### Research
- 仓库 `VERSION` 已是 `0.7.2`；helper 与 e2e 实现匹配
  `docs/superpowers/specs/2026-08-12-observability-metrics-hints-design.md`。
- 已安装 skill 仍为 `0.7.1`（`preflight` 提示 upgrade）；Cursor rules 仍是旧 Health 段。
- 章程/架构/分类/开发指南相对 0.6–0.7 实现滞后：缺 `obs.sh`/`eval.sh`/`upgrade`、
  `search` 行丢掉 raw/superseded 默认过滤、CLASSIFICATION 仍把 `templates/skill.md`
  当 agent 真源并暗示不存在的 `merge` 子命令、`DEVELOPMENT.md` 仍写 `mm_dispatch` /
  `mm_vault_path`。

### Innovate
- 只改文档对齐现网，不 bump 版本、不改 helper。安装侧滞后用 `upgrade` 解决，不手改
  `~/.cursor/rules`。

### Plan
- 用户本轮明确要求更新相关文档；范围 = 章程与 docs 对齐 0.7.2 实现。

### Execute
- `AGENTS.md`：布局、`upgrade` 表面、health 优先字段、preflight 过渡字段措辞。
- `docs/ARCHITECTURE.md`：分层图含 obs/eval/ledger；search 默认过滤；capture 写路径。
- `docs/CLASSIFICATION.md`：`.memovault/`；skill 体例；`suggest` 信号；`dedupe`。
- `docs/DEVELOPMENT.md`：真实函数名；测试节改为英文。
- `README.md` / `README_CN.md` / `SKILL.md`：Health 协议与过渡字段说明。

### Review
- 对照：命名合同未改；0.7.2 规格行为未改；文档不再声称「所有子命令都在 fs.sh」。

## 19. Entry: 增加 CHANGELOG.md（2026-08-14）

### Research
- 仓库有 `VERSION` 与 `docs/RIPER.md`，没有面向人的发布记录。用户要求在项目里维护 changelog。

### Innovate
- A 根目录 `CHANGELOG.md`（Keep a Changelog）/ B `docs/CHANGELOG.md`。选 A：与
  `README.md` / `LICENSE` 并列，是常见发布入口。RIPER 仍作过程记录。

### Plan
- 用户明确要求生成该文档。

### Execute
- 新增 `CHANGELOG.md`（0.1.0–0.7.2，据 RIPER 与 git 历史）。
- `AGENTS.md` 布局、`README.md` / `README_CN.md` 文档表、`DEVELOPMENT.md` 版本约定。

### Review
- 无 helper 行为变更。

## 20. Entry: 分词召回 + 诚实 7 天观测 0.8.0（2026-08-26）

### Research
- 本机 vault：4 词以上 recall 全 miss；`health` 的 `*_7d` 等于全历史。根因：
  `rg -- "$q"` 整句匹配，以及 `mm_obs_field` 把行首 `ts=` 解析成 `ts=2026-08`。
- `capture_after_miss` 按 UTC 日桶无时序，仪式性 miss 会污染整天的 capture。

### Innovate
- 方案 A：分词 OR + 修 ts + 收紧 capture_after_miss（相对 B 只做库内卫生、C 向量）。
- 分词选 OR（按命中词数排序）而非 AND，以免 4 词查询过严。

### Plan
- `docs/superpowers/specs/2026-08-26-recall-token-obs-design.md`
- `docs/superpowers/plans/2026-08-26-recall-token-obs.md`
- 用户本轮明确要求落实方案 A。

### Execute
- `mm_obs_field` 先行匹配行首 `key=`；`capture_after_miss` 改为更早 miss + 标题重叠或 30 分钟窗；`wide_query_7d` / `hint=wide_query`。
- `mmfs_recall` 按空白分词、`rg -F` 并集、按 token 命中数排序；ledger `token_n=`。
- eval 夹具 c3；协议 1–3 词；VERSION `0.8.0`。

### Review
- `./scripts/e2e/run.sh`：pass=122 fail=0。本机 vault：`recall "PERC copyback RAID 换盘"` 命中 SOP；health `recall_7d` 不再等于全历史。

## 21. Entry: recall 跳过 MOC + 0.8.0 合并缺口（2026-08-27）

### Research
- 方案 B 的 evergreen MOC 在 token-OR 下挤掉 leaf（`recall KillMode` 前五无 KillMode 笔记）。
- 审查：INSTALL 未写 0.7.2→0.8.0 必须 upgrade；`wide_query` 无 e2e；epoch=0 重叠不要求同日；vault 一篇笔记含明文 key。

### Innovate
- 只在 `mmfs_recall` 跳过 MOC，不改 `search`。不新增 `--include-moc`。密钥只改本机 vault，不进 git。

### Plan
- `docs/superpowers/specs/2026-08-27-recall-skip-moc-design.md`
- `docs/superpowers/plans/2026-08-27-recall-skip-moc.md`
- 用户要求按建议定 spec 后落地。

### Execute
- `mmfs_is_moc`；recall FTS + 一跳跳过 MOC；epoch=0 重叠须同 UTC 日；wide_query hint e2e；INSTALL / SKILL / protocol / CHANGELOG。
- 本机改写 openclaw-home 笔记，去掉密钥值。

### Review
- `./scripts/e2e/run.sh`：pass=127 fail=0。本机 `recall KillMode` / `recall PERC` 前五无领域 MOC。

## 22. Entry: health 功效块 + 对照 0.8.0（2026-08-27）

### Research
- 现网 `health` 偏 L0 库存；ledger 已记 `read`/`feedback`/`distill` 但不打印。
- 无词数桶、无上一窗、无快照差、无 `summary=`；`cite_rate` 分母是 hits；`heat_evergreen` 含 MOC。

### Innovate
- 方案 A：扩展 `health`（不新开子命令）。相对 B 新 `report` 命令、C 仅 canvas 交付。

### Plan
- `docs/superpowers/specs/2026-08-27-health-efficacy-design.md`
- `docs/superpowers/plans/2026-08-27-health-efficacy.md`
- 用户选 A，并要求功效（不只卫生）可观测。

### Execute
- `mm_obs_health`：`moc_count`；7d `read`/`feedback`/`distill`/`use_rate`/`hit_unused`/`read_uncited`；token-n 桶；prev 7d；`health-snap.log` + `delta_*`；`summary=`；`hint=low_use`。
- 协议 / SKILL / ARCHITECTURE / AGENTS / README* / CHANGELOG；e2e 06-obs 孤立 ledger。

### Review
- `./scripts/e2e/run.sh`：pass=142 fail=0。本机 `health` 的 `summary=` 见本轮实测。

## 23. Entry: CLI snippet library (2026-09-04)

### Research
- pet is an interactive TOML CLI snippet manager (fzf, exec, gist). Conflicts
  with vault-only writes, bash-only runtime, and non-interactive agents.

### Innovate
- A wrap pet. B bash-native pet semantics in vault (chosen). C reuse
  `new`/`search` only.

### Plan
- `docs/superpowers/specs/2026-09-04-snippet-library-design.md`
- `docs/superpowers/plans/2026-09-04-snippet-library.md`

### Execute
- `scripts/lib/snip.sh`: `snip new|list|search|get|rm` (alias `snippet`); fence
  extract; `<name=default>` expand; never exec.
- `scripts/lib/fs.sh`: `kind: snippet` enum; heat `growing`; default
  search/recall exclude; `--include-snippet`; `--kind snippet` implies include.
- `scripts/lib/obs.sh`: `kind_snippet=` after `kind_skill=`.
- `scripts/memovault.sh` dispatch + usage; `scripts/e2e/suites/10-snip.sh` +
  `run.sh` suite list.
- `SKILL.md` / `_protocol.md` CLI snippets protocol; ARCHITECTURE /
  CLASSIFICATION / DEVELOPMENT / AGENTS / README*; `VERSION` `0.9.0`;
  CHANGELOG `[0.9.0]`.

### Review
- `./scripts/e2e/run.sh`: pass=178 fail=0. `bash -n` clean.
- `grep -E 'eval |sh -c|bash -c' scripts/lib/snip.sh`: no match.

## 24. Entry: 中文自检报告格式（2026-09-01）

### Research
- 2026-09-01 本机 `health`：检索 labeled 高、`use_rate` 低；用户要求把报告写成中文并固定格式。

### Innovate
- 报告进 git `docs/health-reports/`，不进 vault；规则与实例分离。

### Plan
- 用户本轮明确要求：中文报告 + 生成规则文档，供后续 agent 复用。

### Execute
- `docs/health-reports/README.md` 格式真源；实例文件名为 UTC ISO 时间戳（`:` 改为 `-`）。
- 首份实例：`docs/health-reports/2026-09-01T01-56-50Z.md`。
- `AGENTS.md` / README* / `CHANGELOG.md` `[Unreleased]` 指针。

### Review
- 章节名与骨架与 09-01 实例一致；无 helper 行为变更，不跑 e2e。

## 25. Entry: recall argv + use-loop protocol (2026-09-09)

### Research
- 2026-09-09 本机 health：28 次 recall 中 5 次 `q=--limit`。`mmfs_recall`
  把 `$1` 当查询。`use_rate=35` 但 `read_7d=2`。用户确认按三条建议执行。

### Innovate
- A 只改协议示例（agent 仍会 flag-first）。B helper 全 argv 解析 + 协议
  read-then-cite（选）。C 同时改 search/dedupe argv（非本包）。

### Plan
- `docs/superpowers/specs/2026-09-09-recall-argv-protocol-design.md`
- `docs/superpowers/plans/2026-09-09-recall-argv-protocol.md`

### Execute
- `scripts/lib/fs.sh` `mmfs_recall`：flag 可在查询前后；空查询报错。
- e2e `03-retrieve.sh`：flag-first 命中 + ledger `q=` 为查询词 + 无查询
  非 0 退出。
- SKILL / `_protocol.md` / AGENTS / ARCHITECTURE / README*：flag-first 与
  read-then-cite。`VERSION` `0.9.1`；CHANGELOG `[0.9.1]`。
- Vault（已确认）：promote「Memory Loop 0.6.0 产品决策」「文档默认使用中文」；
  沉淀一条 flag 顺序 atom。

### Review
- `./scripts/e2e/run.sh`: pass=182 fail=0. `bash -n` clean on helper + lib.
- Vault: two promotes to growing; atom `recall 允许 flag 写在查询前`.






## Entry: rolling health windows and recall baseline (2026-11-25)

- Research: issue #1 identified UTC calendar bucketing and substring-based
  evaluation as sources of ambiguous evidence.
- Design: share one observation instant across health metrics and use the
  existing recall ranking with read-only structured evaluation.
- Plan: the issue comments record the approved boundaries, compatibility,
  fixture groups, and verification criteria.
- Execute: add rolling-window metadata, snapshot compatibility, and a
  20-case labeled recall baseline. Keep the P0 scope to reporting and evaluation.
- Review: see [issue #1](https://github.com/askdaddy/MemoVault-SKILL/issues/1)
  for the frozen plan and verification results.

### 2026-12-16 - Optional recall attribution (#3)

- Research found that totals and lossy titles cannot identify an attempt.
- Innovation selected explicit caller IDs over time matching or a shared cache.
- The approved [plan](https://github.com/askdaddy/MemoVault-SKILL/issues/3#issuecomment-7760503659)
  fixes the window, compatibility, independent conversions and sample outcomes.
- Execute adds opt-in evidence and reuses the health window and ranking.
- Review checks the mixed ledger, isolation and both platform gates on #3.

### 2026-12-16 - Miss diagnostics (#4)

- Research distinguished lossy legacy keys from explicit attempts.
- Innovation selected versioned keys and direct parent links over time
  matching and semantic clustering.
- The approved [plan](https://github.com/askdaddy/MemoVault-SKILL/issues/4#issuecomment-7760550274)
  builds on the verified #3 baseline at 8955a3c.
- Execute shares the trace aggregation across health, stats and local ranking.
- Review checks the 9-miss example, privacy, compatibility and platform
  regressions. The independent verification record belongs to #4.

## 2026-12-16 | Stable releases and upgrades for v0.11.0

- Research found that local source selection could track unpublished
  commits and bypass a global skills.sh lock. The previous release and
  the merged changes for #3 and #4 provide the comparison baseline.
- Innovate compared tracking main, choosing a local tree and pinning the
  published GitHub tag. A stable tag gives a reproducible target. Explicit
  offline development remains available.
- Plan approved version synchronization, stable checks and protected
  upgrades, verification of the merged commit on both platforms, publication
  and a separate global install. Keep vault notes and agent settings intact.
- Execute added the release commands, upgrade transport, backup and recovery,
  plus release and installation documentation. The metadata change includes
  the previous health archive and #3 and #4 in the changelog.
- Review covers invalid versions, release lookup errors, moved tags, offline
  preflight, downgrade safeguards, recovery and preservation of configuration.
  The remote commit, E2E counts and evaluation summary belong in the Release
  after both gates pass. See [Release guide](RELEASE.md).

### 2026-12-18 - Security maintenance for the v0.11 line

- Research checked the released tree and the installer against the reported
  findings. The approved scope is S-01 through S-04. Installation defaults
  and product diagnostics remain unchanged.
- Innovate and plan chose shared physical path checks over string prefixes,
  preserving the Bash 3.2 runtime and explicit fixture roots.
- Execute S-01 validates references, write destinations and scan roots.
- Review S-01 caught a trusted root containing a parent segment in the release harness. Validate only the untrusted suffix and check the physical result.
- S-02 uses pinned commits for the two historical releases. New releases
  require an immutable GitHub Release and a verified subject for the fixed
  repository, tag and SHA. Stage the same commit for both installer paths.
  Retire the unverified remote bootstrap. No repository setting is changed.
- Review S-02 covered 50 offline assertions on macOS and isolated real skills.sh
  installation, upgrade and rollback between the two historical releases.
  Future release proofs use a transport fixture until publication.
- S-03 keeps legacy output for callers and uses a JSON Lines envelope in
  the new protocol. A separate explicit refresh updates an existing managed
  block. Data labels complement the host authorization policy.
- Review S-03 covers one-record framing, unchanged legacy text, trace
  attribution, a preview without configuration writes and an idempotent
  managed block refresh. Host behavior needs a separate exercise.
- S-04 replaced dynamic variable evaluation with explicit inventory and
  rolling-window arguments. Validate decimal syntax and size before arithmetic.
  Review covers malformed and duplicate fields, rate sentinels, legacy modes,
  and recovery on the next snapshot.
- Integration review caught an alternate spelling of the same install
  directory in the release harness. Match filesystem identity for skills.sh
  ownership. Exercise literal paths in configuration and graph results.

### 2026-12-21 - Publish v0.11.1

- Research confirmed the v0.11.0 baseline and the isolated S-01 through
  S-04 results. Repository immutability was initially off.
- Innovate kept the metadata in the security PR so the reviewed tree can
  be tested and published directly from the resulting main commit.
- Plan approved an immutable release after both platform checks and the
  20-case comparison, followed by proof and external rating checks.
- Execute enabled repository immutability, synchronized the version and
  installation examples, and dated the security notes. Keep the historical
  commit pins and the local skill installation unchanged.
- Review checked the release metadata and Bash syntax. The final merge
  commit and platform results belong in the GitHub Release. Verify the
  signed subject separately after publication.

### 2026-12-22 - Shared Markdown diagnostics (#10)

- Research confirmed that preflight reports configuration even for a missing path.
- Design kept that contract and chose an independent access check.
- The approved plan covers offline diagnostics and two isolated callers.
- Execute added doctor, access checks and shared-directory guidance.
- Review uses a disposable vault and command sentinels for external actions.

## 2026-12-22 · Issue #11 · Relation contract

Research found filename-order collisions and divergent link interpretation.
The approved design uses a per-call inventory and a portable awk scanner
instead of a rendering dependency. Execute adds occurrence spans, explicit
resolution states and install guards. Review checks suites 09, 14 and 18,
including byte positions, duplicate titles and optional schema fields.
Graph queries and mutations follow in #12 and #13.

## 2026-12-22 · Issue #12 · Graph projections

The legacy prefix scan missed Markdown edges and confused similar names.
The approved plan shares one validated v1 view across query projections,
with distinct graph and brain inventory scopes. Review checks an independent
graph fixture, legacy snapshots, both search backends and unchanged recall
fixtures. No historical reports were edited.

## 2026-12-22 · Issue #13 · Safe relocation and integration

Relative destinations depend on both endpoints. The approved plan replaces
move-first text substitution with staged byte edits and a v1 graph check.
A private snapshot costs temporary space but supports comparison and
recovery without a permanent index. Review covers both source and target
moves, interruption and separate simulated agent homes. The integration
gate compares the same Git archive on macOS and Linux against the existing
v0.11.1 recall fixtures. Release and global installation remain separate.

## 2026-12-23 · Issue #18 · Recall attribution

The relation resolver could open a unique title or alias while the
observation layer still discarded it. The approved design reuses the
resolved path and explicit caller-supplied attempt. Review checks four
reference forms, interleaved callers, ambiguous names and protocol preview.
No new configuration is installed by this change.

## 2026-12-23 · Issue #19 · Direct recovery

Retry and search totals overlap. The approved partition counts each valid
parent once after collision checks. Review uses a shared parent, a retry
chain, missing evidence and empty denominators. Existing summary, hints,
query ranking and snapshot comparisons retain their previous meanings.

## 2026-12-23 · Issue #20 · Source and position

Display text can imitate a graph hint. The approved design joins structured
directions after truncation, preserving the actual ranking. Review compares
both output formats and replays old and new ledger records. Evidence is
counted separately for positions, recall attempts and shared cited paths.

## 2026-12-23 · Issue #21 · Observation, quality and cost

Snapshot deltas do not describe adjacent windows. A single ledger read and
two independent passes reuse the approved attribution and recovery logic.
A paired fixture comparison distinguishes case gains from distinct targets.
A synthetic ring measures independent CLI calls, including graph setup.
Review checks window boundaries, privacy, threshold and execution errors,
both search backends, three benchmark sizes and the unchanged 20 cases.
No continuous monitoring or real-vault study is part of this change.

## 2026-12-23 · Issue #26 · Note identity and filters

A filename derived from a title can point to a different file. Keep the
approved equal-priority stem and title lookup and compare cached names
as strings. Normalize CRLF at the property reader. Review uses colliding
names, reversed inventories and filtered candidates in both directions.

## 2026-12-23 · Issue #27 · Relocation boundaries

Replaying #16 and #17 exposed both over-editing and skipped body links.
The approved fix keeps byte offsets on the original lines and aligns the
header and scalar rules. Independent tree comparisons complement staged
relation checks. Review includes recovery faults and ambiguous headers.

## 2026-12-23 · Issue #28 · Access counts and recovery

The original path protocol exposed title mismatches in reuse metrics.
Field-like text also produced false recoveries. Retain the ordered
ledger format and the approved rolling windows. Share the recall field
parser and resolve access counts separately from trace conversion.
Review includes mixed readers, ambiguous titles and invalid hit evidence.

## 2026-12-23 · Issue #29 · Evaluation and joint review

The first-line pipe confused normal early termination with search failure.
Alias resolution also differed from the scorer. The approved evaluation
keeps raw scores, groups only verified targets and reports conflicts.
Review includes traversal permissions, reordered cases, both backends,
three ring sizes and all preceding integration regressions.

The first joint review reproduced a mawk membership test that inserted
the lookup key before reading it. Test membership before assigning.
A second byte check exposed a YAML title comment outside the supported
scalar syntax. Stop before overwriting it and verify the unchanged tree.
The acceptance thresholds and fixture remain unchanged.

## 2026-12-23 - Prepare v0.12.0

- Research verified the v0.11.1 release identity and the integrated
  Markdown, graph and observability changes at `6516d28`. The command
  inventory omitted nine accepted spellings.
- Innovate kept release preparation in a separate documentation and
  metadata PR so the tested runtime and evaluation fixtures stay intact.
- Plan approved a minor release with a complete command inventory,
  consistent installation examples and fresh tests on the final main SHA.
- Execute synchronized version fields and tag references, updated the
  three explicit upgrade examples and documented the CLI and its aliases.
- Review passed the release metadata check. Both command tables match all
  44 dispatch spellings. Ordinary and paired results for the 20 cases
  match the integrated baseline byte for byte. After merge, gate publication
  on the official verifier and isolated joint checks, including unprivileged
  permission tests, paired evaluation, mixed ledgers and measured latency.
  Record the tested SHA in the Release and verify its signed subject.

## 2026-12-25 - Issue #41 - Offline graph evaluation

- Research separated structural reachability, distinct recall gains and
  labeled relevance. The historic private snapshot could not be restored.
- Innovate chose a development driver to keep installed commands stable.
- Plan approved the isolated four-arm comparison, fixed samples, failure
  checks and paired ring and dense timing runs.
- Execute added the driver, independent fixtures, regression checks and
  reproduction guide without changing the recall implementation.
- Review tracks the exact tested revision and platform evidence in
  [Issue #41](https://github.com/askdaddy/MemoVault-SKILL/issues/41).

## 2026-12-25 - Issue #42 - Protect direct recall hits

- Research reproduced a hotter neighbor ahead of the sole literal match
  and a reverse-only neighbor below the default limit on the #41 runtime.
- Innovate compared weight changes with explicit protection and bounded
  allocation. Explicit slots make the loss of a forward position visible.
- Plan approved the three quota trials, fixed gates and isolated paired
  evaluation against the merged #41 revision.
- Execute grouped eligible neighbors by supporting seed and direction,
  protected strong direct hits and kept one reverse-only slot within the
  existing graph positions. The CLI and event schema stay unchanged.
- Review records the retained strategy, directional costs, per-case checks
  and latency matrix in [Issue #42](https://github.com/askdaddy/MemoVault-SKILL/issues/42).

## 2026-12-28 - Issue #43 - Explain authored relations

- Research checked ordinary links in both directions on merged #42 and
  kept the historical lexical counts separate from explicit reasons.
- Innovate compared extending v1 with an optional occurrence stream.
  The separate stream keeps the diagnostic and rewrite contract intact.
- Plan approved seven types, bidirectional evidence, compatibility tests
  and paired measurements on the frozen #41 inputs.
- Execute added the optional JSON view after ranking, including source
  byte ranges and conflicting claims. Plain links need no migration.
- Review tracks platform checks, observed coverage and outstanding human
  judgments in [Issue #43](https://github.com/askdaddy/MemoVault-SKILL/issues/43).

## 2026-12-28 - Issue #44 - Find related notes before capture

- Research confirmed the absence of both commands on merged #43 and
  reproduced the original and identity-filtered discovery controls.
- Innovate compared automatic changes during capture with a separate
  read-only operation. The latter preserves consent and supports refusal.
- Plan approved a 16 KiB pipe, note and draft modes, independent quality
  samples, capture rehearsals and preservation of the r4 protocol.
- Execute added shared-evidence ranking, the paired #41 measurement modes
  and r5 capture guidance. The helper never adopts suggestions itself.
- Review tracks the exact revisions, costs, disputed cases and boundaries
  in [Issue #44](https://github.com/askdaddy/MemoVault-SKILL/issues/44).

## 2026-12-30 - Issue #45 - Trace an explicit two-hop path

- Research reproduced the missing counterexample on merged #44 even at
  limit 100. The old helper returned the shared premise but missed the
  author of the counterexample.
- Innovate compared recursive CLI calls and persistent indexing with
  reuse of one command's identity and evidence view.
- Plan approved explicit note exploration and a separate offline query
  experiment. Default recall continues to follow only one hop.
- Execute added bounded expansion, source ranges, truncation reporting
  and paired evaluation with checks against source bytes.
- Review tracks verified paths, displacement, platform checks and costs
  in [Issue #45](https://github.com/askdaddy/MemoVault-SKILL/issues/45).

## 2026-12-30 - Issue #46 - Measure additional cited results

- Research reproduced three citation events reaching two positions.
  An edgeless fixture also gained a result through exact-hit protection.
- Innovate compared filtering neighbors, replaying old requests and
  reusing the graph-off sort before protection. Only the last approach
  keeps the original scores and recovers displaced results in one call.
- Plan approved explicit local pairing, separate replay diagnostics,
  independent answer review and no natural collection by default.
- Execute added versioned position summaries, read-only reuse reporting
  and independent offline checks on the merged #45 baseline.
- Review tracks synthetic evidence and the limits of natural attribution
  in [Issue #46](https://github.com/askdaddy/MemoVault-SKILL/issues/46).

## 2026-12-31 - Issue #56 - Compare value at equal review cost

- Research found that extra positions accounted for 61 of 62 additional
  historically linked directions. An unlinked result still needs review.
- Innovate chose an offline packet and a separate private mapping over
  sharing a ranked spreadsheet or deploying a review service.
- Plan approved independently judging link value and task help, preserving
  unknowns and evaluating the held-out families at three budgets.
- Execute reused the staged comparison, ranking and recall checks. Only
  curated context enters shuffled packets. Historical counts stay separate.
- Review pairs the public positive and negative controls with the former
  CLI regression suite. See the [first report](DEVELOPMENT.md#first-offline-report-2026-12-31)
  and [Issue #56](https://github.com/askdaddy/MemoVault-SKILL/issues/56).
  An effective relationship in a real task requires separate evidence.
