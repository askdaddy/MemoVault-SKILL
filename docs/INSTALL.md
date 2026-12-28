# Install guide

How to install MemoVault into the canonical source location and inject it into
one or more coding agents.

## 1. Prerequisites

- Bash, `find`, `awk`, `mv`, `mktemp`. `rg` (ripgrep) recommended; `grep` is the
  fallback for search.
- Use git and an authenticated GitHub CLI with `gh release verify` for
  new releases. Normal vault commands remain offline.
- `jq` only for the optional `--register-vault` step (the helper itself does not
  need it).
- Obsidian is optional. Install it only if you want to browse the vault in the
  desktop app. The helper never depends on the Obsidian CLI or on the app
  running, so there is no "must enable Settings -> Command line interface" step
  anymore.

### Windows

Windows is supported only through WSL2. Install WSL2 and run the same bash
commands from inside the WSL shell. No native `.ps1` implementation is
maintained.

## 2. Concepts

- **Skill source** = `~/.agents/skills/memovault/`. The authoritative copy of the
  skill that the helper and the docs live in.
- **Knowledge vault** = `~/.agent-memo-vault/`. The shared Markdown directory where notes
  are written. Override with `AGENT_MEMO_VAULT`.
- **Adapter stub** = the small file dropped into each agent's rules/skill
  location. It points to the skill source so there is one source of truth.

### Local diagnostics

After obtaining a trusted copy, use the same absolute directory for each
agent, either through its environment or the installed helper's configuration.
An explicit environment value takes precedence over that configuration.
The fallback is `~/.agent-memo-vault`. From the checkout run

```bash
export AGENT_MEMO_VAULT="$HOME/.agent-memo-vault"
./scripts/memovault.sh preflight
./scripts/memovault.sh doctor
```

Compare the vault paths from both callers. Split each output line at the
first equals sign. `ready` and `read-only` return success when search is
available. Read-only access may prevent ledger and note writes. For
`missing`, check the path or explicitly initialize the directory. For
`invalid` or `inaccessible`, check path boundaries and permissions.
These failures and `search=unavailable` return nonzero. Install grep or
ripgrep if necessary. Local use falls back to grep when rg is absent.

Diagnostics never create files or try to register the directory. No GUI,
network or permanent index is needed for local memory. Only acquisition
and online updates need network access. Obsidian registration is an explicit
option. Existing agent instructions stay in place until explicitly refreshed.

## 3. Install

Verify a release before installing or running any file from it. From
v0.11.1 onward require an immutable release. Use `gh release verify <tag>
--repo askdaddy/MemoVault-SKILL` and compare the signed repository,
tag and SHA to the checkout and skills.sh lock. Stop on any mismatch or
missing proof. The two historical releases predate attestations. Their
reviewed commit pins are listed in the [release guide](RELEASE.md).

### Global Codex via skills.sh

For a new install, use Node.js with npx and git. Pin the repository tag and
select the root skill to avoid installing the nested testing skill.

```bash
npx -y skills@1.11.0 add 'askdaddy/MemoVault-SKILL#v0.12.0' --skill memovault -g -a codex -y --no-config --no-telemetry
npx -y skills@1.11.0 list -g -a codex
~/.agents/skills/memovault/scripts/memovault.sh preflight
```

This installs the skill at `~/.agents/skills/memovault`. It does not inject
agent rules or scaffold a vault. The runtime uses the default path or
`AGENT_MEMO_VAULT`. For existing installations use section 8. Direct
reinstallation can remove local files such as `env.sh`.

### Native installation

Use a complete verified checkout for adapter injection. The installer
rejects standalone scripts and input from a pipe. Overrides for a bootstrap
repository or ref are no longer used. Explicit offline development can
still select a trusted local tree. Never run an unreviewed development tree.

## 4. Commands

Run from the verified repository root.

```bash
# No flags: same as --all
./install/install.sh

# Install the skill source and scaffold the vault (no agent injection yet)
./install/install.sh --source-only

# Optional: register the vault into Obsidian for browsing (backs up obsidian.json first)
./install/install.sh --register-vault

# Inject into one agent
./install/install.sh --agent claude

# Inject into every supported agent
./install/install.sh --all

# Preview without writing
./install/install.sh --agent cursor --dry-run

# Check source + always-on injection (no writes; exit 1 if incomplete)
./install/install.sh --verify

# Use a non default vault location
./install/install.sh --agent claude --vault ~/MyVault

# Embed the full SKILL.md for Claude only
./install/install.sh --agent claude --inline
```

Flags:
- (no flags): same as `--all`.
- `--source-only`: copy skill to the source dir and scaffold the vault only.
- `--register-vault`: optional. Adds `~/.agent-memo-vault` to `obsidian.json` as
  `agent-memo-vault` (id derived from the path) so you can browse the vault in
  the Obsidian desktop app. This is NOT required by the helper; the helper never
  reads `obsidian.json` and never checks whether the app is running. Skipped
  silently if `obsidian.json` is absent; prints guidance instead.
- `--agent <name>`: inject into one agent.
- `--all`: inject into every agent in `targets.sh`.
- `--vault <path>`: override the vault path (and `AGENT_MEMO_VAULT`).
- `--source <path>`: override the skill source dir.
- `--inline` embeds the full `SKILL.md` for Claude only.
- `--force`: overwrite existing files.
- `--force-fs`: deprecated. Accepted for backward compatibility but is a no-op:
  the runtime is always shell, so there is nothing to force. Prints a warning.
- `--dry-run`: print actions only.
- `--verify`: read-only check of skill source, vault scaffold, and always-on
  agent injections. Optional `--agent` to limit scope. Exit 1 on failure.
- `--check-protocol` compares installed instructions offline. See
  [Verify](#7-verify) for the separate read-only mode and return codes.
- `--stdout`: print the rendered body for one agent (for UI-only targets such as
  Trae global AI Rules) instead of writing a file; requires `--agent <name>`.

## 5. Environment

`scripts/memovault.sh` defaults `AGENT_MEMO_VAULT` to `~/.agent-memo-vault`, so no
global export is required. The helper sources `~/.agents/skills/memovault/env.sh`
at startup, so anything pinned there applies to every caller (agents rarely
export env vars themselves) without each agent sourcing it. The installer writes
that file:

```bash
export AGENT_MEMO_VAULT="${AGENT_MEMO_VAULT:-$HOME/.agent-memo-vault}"
```

`MM_FORCE_FS` is deprecated and ignored by the helper. If you previously used
`install.sh --force-fs` to write `MM_FORCE_FS=1` into `env.sh`, that line is
now harmless: the helper prints a one-line deprecation warning and proceeds as
shell. You can remove the line from `env.sh` on your next upgrade; the installer
no longer adds it.

You may still source env.sh from your shell rc for your own terminal use (not
required for the helper):

```bash
echo 'source "$HOME/.agents/skills/memovault/env.sh"' >> ~/.zshrc
```

## 6. Supported agents and locations

Default install locations (personal/global). Override per agent by editing
`install/targets.sh`.

| Agent | Kind | Default location |
|---|---|---|
| claude | skill | `~/.claude/skills/memovault/SKILL.md` |
| pi | native | `~/.agents/skills/memovault/` (self-contained; auto-discovered) |
| codex | agents | append block to `~/.codex/AGENTS.md` |
| opencode | agents | append block to `~/.config/opencode/AGENTS.md` |
| crush | agents | append block to `~/.config/crush/AGENTS.md` |
| gemini | agents | append block to `~/.gemini/GEMINI.md` |
| cline | rules | `~/.cline/rules/memovault.md` |
| cursor | rules | `~/.cursor/rules/memovault.mdc` |
| trae | native | `~/.agents/skills/memovault/` (skills dir, if enabled) or paste `install.sh --agent trae --stdout` into Trae Settings -> AI Rules |
| copilot | agents | `~/.config/github-copilot/instructions.md` (append block) |

- The canonical skill home is `~/.agents/skills/memovault/` (self-contained:
  SKILL.md + scripts + templates + docs). `pi` and `trae` are `native`: they read
  this folder directly, so `--agent pi` / `--agent trae` just (re)install the
  source here. Other agents normally get a pointer or rules block. Claude
  can also receive a full copy with `--inline`.
- `cline`, `crush`, `copilot` global paths vary by version. The installer creates
  missing parent directories. If your tool reads a different path, set it in
  `targets.sh` and re-run.
- Trae can use the shared skills directory (enable "`.agents` skills directory"
  in Trae Settings) for auto-discovery, or `install.sh --agent trae --stdout`
  pasted into Trae Settings -> AI Rules for always-on global rules.
- For project-scoped agents (Copilot repo instructions, Cursor project rules),
  prefer running `install.sh` inside that repo with the project path.

## 7. Verify

### Installation structure

```bash
./install/install.sh --verify --agent cursor
~/.agents/skills/memovault/scripts/memovault.sh preflight
~/.agents/skills/memovault/scripts/memovault.sh doctor
```

`--verify` checks the source, executable helper, vault scaffold and required
injection. Omit `--agent cursor` to include all targets. Missing required
items return 1. Investigate each failure before changing anything. Older
instructions can pass this structural check.

### Installed protocol revisions

Use a verified installer with `--check-protocol` in its help. This installer
option requires `sha256sum` or `shasum` and runs offline without Git
history, vault access or writes. It never runs the inspected helper or
sources its `env.sh`. The helper has no protocol check subcommand.

```bash
./install/install.sh --check-protocol --agent codex
./install/install.sh --check-protocol --all
./install/install.sh --check-protocol --source "$HOME/.agents/skills/memovault"
```

The syntax is `--check-protocol [--source DIR] [--source-spelling DIR] [--agent NAME | --all]`.
Omitting the selector checks all ten targets in `install/targets.sh` order,
including agents you may never have configured. Use a single name to check
only that client. Supply each option once and run other modes separately.
Keep `--check-protocol` in the command. By itself, `--all` installs adapters.

`--source` overrides `MEMOVAULT_SOURCE`, which defaults to
`~/.agents/skills/memovault`. The installer and inspected source must agree
on skill version and protocol reference files. Different directories are
fine. The comparison uses the configured vault default literally and
ignores a temporary `AGENT_MEMO_VAULT` override.

Each target gets one line. This example shows a match against v0.12.0
templates in a checkout with the check enabled.

```text
agent=codex kind=agents skill_version=0.12.0 expected=r4 detected=r4 status=current reason=exact next=none runtime=unverified
```

`expected` and `detected` are protocol revisions. `unknown` means there is
no reliable match and `na` means no separate protocol applies. Changing
only the skill version leaves standard adapter revisions unchanged.

| Exit | Status | Evidence and next step |
|---|---|---|
| 0 | `current` | Exact current rendering. No file change needed (`none`). |
| 0 | `inline_current` | Claude's entire file matches the installed `SKILL.md`. |
| 0 | `native` | Pi or Trae has a shared source and executable helper. Check client discovery (`check_client`). |
| 1 | `stale` | Exact match for a known older rendering. Preview a managed block (`preview_refresh`) or standalone file (`preview_stdout`) locally. |
| 1 | `drift` | Unrecognized bytes, including possible edits, path changes or an unmatched inline copy. Review manually (`review`). |
| 1 | `missing` | File absent or both block markers missing. Confirm the intended installation (`check_install`). |
| 1 | `invalid` | Incomplete, repeated, damaged or reversed markers. Back up and repair boundaries manually (`repair`). |
| 2 | `unsafe`, `unreadable`, `unavailable` | Inspect path safety, permissions, dependencies or comparison errors (`inspect`). Stop before changing files. |

The highest code wins across targets. Global errors also return 2.
Check the options for `invalid_arguments` and source access for
`source_unavailable`. For `source_mismatch`, use the matching verified
installer. A single global `catalog_invalid` line can mean the running
installer has a missing, empty or incomplete checker module. Start with
a trusted, complete copy of the installer. If the error persists, check
the protocol catalog and templates in the inspected package. No agent
was classified by that global error. Do not refresh instructions to
resolve it.

- The five `agents` targets compare only the bytes inside one ordered
  pair of standalone `<!-- begin memovault -->` and `<!-- end memovault -->`
  lines. Surrounding instructions remain outside the comparison.
- Claude pointers, Cline rules and Cursor rules compare the entire file,
  including headers, line endings and the final newline. Claude's pointer
  version field alone carries no revision evidence. Existing unmarked
  standard v0.12.0 instructions can match r4 without migration.
  The newer r5 shared body adds optional capture suggestions for the eight
  standard adapters. An exact r4 block is historical under that catalog.
  Upgrading files alone does not refresh client instructions.
- Every result has `runtime=unverified`. Open a fresh client session and
  confirm which rules actually loaded. A disk match alone cannot establish
  recall, tracing or use of a note.

See [Refresh embedded instructions](#refresh-embedded-instructions) for
local previews, approval and rollback.

#### Check an original source spelling

An installation made with a path containing `/step/../` can appear to
drift when checked with a shorter spelling of the same directory. The
file stores paths literally. Run the normal check first. If it reports
`drift` and `--help` lists `--source-spelling`, you can test one original
absolute path from a trusted installation record. Never take this value
from agent instructions or notes. Without a trusted record, stop and
review the file locally.

Set `active_source` to the installation being checked and `original_source`
to its original absolute spelling. Keep both values local.

```bash
./install/install.sh --check-protocol --agent cursor \
  --source "$active_source" --source-spelling "$original_source"
```

`--source` selects the installation. Using it alone to switch paths can
select a different copy. The optional `--source-spelling` value must lead
to the same directory. The checker examines each component before
crossing `..` and verifies directory identity before trying the spelling.
It keeps the same agent file, templates and configured vault default.
Only the rendered source and helper paths change for this comparison.
The check never opens the vault.

| Reason | Meaning and next step |
|---|---|
| `source_spelling_current` | The alternate spelling reproduces the current template exactly. Review which spelling to keep. |
| `source_spelling_historical` | It reproduces a known older template exactly. Review the original installation before considering a preview. |
| `unrecognized` | The exact comparison still fails. Look for local edits or a changed vault default. |
| `spelling_unavailable` | A path component is missing, unsafe or inaccessible. Stop and check the trusted path. |
| `spelling_mismatch` | The directories differ, even if the packages are identical. Check for a move or another copy. |

The first three reasons retain `detected=unknown`, `status=drift`,
`next=review` and exit 1. The last two are global errors with exit 2.
Normal exact matches, including known historical revisions, take
precedence when both paths are valid. Omitting the option preserves
the original check. No result proves how a file was edited or which
instructions a client loaded. Review changes before approving any refresh.

## 8. Upgrade

`version` and `preflight` are offline. Upgrades require git. For releases
after v0.11.0 the GitHub CLI must validate the signed release subject.
The curl and Node.js fallback can look up historical pinned releases only.
If there is a global skills.sh lock, Node.js checks its ownership. A
managed install also needs npx. Keep credentials out of configuration files.

```bash
MM="$HOME/.agents/skills/memovault/scripts/memovault.sh"
"$MM" version
"$MM" check-update
"$MM" upgrade --dry-run
"$MM" upgrade
"$MM" upgrade --version 0.12.0
```

When migrating from an older installer, start in a verified checkout of
the new release. Run `./install/install.sh --upgrade --dry-run` followed
by `./install/install.sh --upgrade`. An older helper cannot retroactively
verify the first upgrade. The new installer compares the full skills.sh
tree with a git archive of the verified commit before invoking the new helper.

- `check-update` prints `status=current|update-available|ahead`, installed
  version, tag and commit. A lookup failure returns nonzero. Pinning
  requires an actual stable Release, including for older tags.
- Equal versions are a no-op unless `--force` is supplied. An intentional
  rollback requires both `--version X.Y.Z` and `--force`. A rollback to
  an older helper restores that release's command set.
- The canonical global Codex installation uses skills.sh with an exact
  ref when its lock identifies this repository. The installer checks
  the resulting ref, SHA and other skill entries. Native installations
  download the same tag using git. Avoid concurrent package updates.
- Both paths print `backup=...` under `~/.agents/backups/`. Existing
  `env.sh` and `.source-origin` carry forward. Agent rules, vault files
  and templates are left alone. Refresh agent rules separately if desired.
  Failures after replacement attempt to restore the old directory and the
  MemoVault lock entry. After an interruption, inspect `backup/source`
  and the installed version. Keep a copy of the failed tree before moving
  the backup back into place. For skills.sh, recover only `skills.memovault`
  from `backup/lock.json` in the current lock. Verify with `preflight`.
- For development only, `--no-pull` chooses the newest complete local tree
  among the installer, recorded origin and cache. `MEMOVAULT_DEV_REPO`
  explicitly selects a tree. Both options bypass GitHub, cannot be mixed
  with a release pin and use the legacy native sync and agent injection.
  Use a separate native installation for development.

### Refresh embedded instructions

Stable upgrades preserve existing client rules. Review previews locally
because they may include private paths and surrounding instructions.
For a single existing `agents` block such as Codex or Copilot, use the
installed JSON-capable helper and its matching installer. For example,
from the installed skill directory run

```bash
./install/install.sh --refresh-protocol --agent codex --dry-run
```

For a standalone file, preview the standard adapter separately with
`./install/install.sh --stdout --agent cursor` (or `cline` or `claude`).
The display includes a trailer. Never redirect the whole preview into
a rules file. Compare Claude inline copies with the installed `SKILL.md`.
Back up the entire original file before any approved manual edit.
Pi and Trae use native discovery and have no managed block to refresh.

Check that the preview includes `recall --json` with `--trace T.A`,
reuse of the returned path for reads and citations, and direct parents
for follow-ups. T.A is a placeholder. The caller supplies a fresh task
identifier and distinct attempts. An old managed block can still retrieve
notes while reporting zero attribution coverage. Check the active host
rules separately from the installed version. Keep existing rules unchanged
until a separate refresh is authorized.

After approval, run `./install/install.sh --refresh-protocol --agent codex`
for the reviewed Codex block only. A change saves the original beside the
file and prints `backup=...`. Keep that copy and verify that everything
outside the markers, the skill configuration and other agents stayed
unchanged. Recheck the selected target and test in a fresh session.

To roll back, pause other writers and compare the current file with the
backup. If nothing else changed, restore the original file and permissions
from that backup. If later edits exist, merge the saved instructions back
without discarding those edits. Recheck the target and reopen the client.
Restoring a known older block should restore its previous `stale` result.

## 9. Uninstall

Remove the injected stub files listed by `--dry-run`, delete
`~/.agents/skills/memovault/`, and (optionally) remove the `agent-memo-vault`
entry from `obsidian.json`. The vault `~/.agent-memo-vault/` is your data; the
installer never deletes it.

### Optional caller groups

The caller can append `--agent NAME` to recall on helpers that advertise
the flag. Use only the actual host name listed by `install/targets.sh`.
Do not assume that an installed adapter proves which agent initiated a
request. Leave out the flag on older helpers and for unknown callers.
No global configuration change, automatic protocol refresh or telemetry
service is required. Keep explicit attempt IDs independent of this label.
