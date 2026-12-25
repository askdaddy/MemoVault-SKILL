# MemoVault

[English](README.md)

多个 Agent 可以共用一个本地 Markdown 知识库。MemoVault 通过 Bash 直接读写文件，
Obsidian 仅用于可选的浏览。为每个 Agent 设置相同的 `AGENT_MEMO_VAULT` 目录，
在仓库中运行 `./scripts/memovault.sh doctor` 即可只读检查本地环境。
详见[配置与诊断](docs/INSTALL.md#local-diagnostics)。

| | |
|---|---|
| Skill 名 | `memovault` |
| 版本 | `0.12.0`（见 `VERSION`） |
| 安装后 skill 源 | `~/.agents/skills/memovault/` |
| 知识库 vault | `~/.agent-memo-vault/` |
| Vault 覆盖变量 | `AGENT_MEMO_VAULT` |
| 热度分层 | `seedling` / `growing` / `evergreen` |
| 可选笔记 kind | `raw` / `atom` / `scenario` / `persona` / `skill` / `snippet` |

## 为什么需要它

Agent 跨会话会丢上下文。MemoVault 提供本地、持久的第二大脑：一次写入，用
`[[wikilinks]]` 串联，用搜索 / 标签 / 回链找回，并按成熟度 `promote`。

Agent 遵循 always-on 记忆协议：`recall` 自动召回、半自动沉淀、把 inbox/raw
蒸馏成 atom/scenario，并把可复用 SOP 记到 `brain/skills/`。`daily/` 仅为
人用/legacy；vault `templates/` 可选（非 agent 写入真源）。`health` 提供
L0–L2 代理指标用于自评。

## 能力

- **写入 / 编辑：** `new`、`append`、`prepend`、`read`、`distill`；`daily`（legacy）
- **检索：** `recall`（词袋 OR + 一跳图 RRF，默认跳过领域 MOC）、`search`（可过滤）、`dedupe`、`eval`
- **可观测：** `cite`、`feedback`、`suggest`、`health`/`stats`（库存 + 功效：`summary=`、词数桶、`use_rate`、上一窗 / `delta_*`、`low_use`）
- **图谱：** `backlinks`、`links`、`orphans`、`unresolved`
- **整理：** `move`、`rename`（链接安全）、`promote`、`supersede`、`moc`
- **分层记忆：** 可选 `kind` + `status`/`supersedes` + `sources`
- **单一 shell 运行时：** 一套 bash/文件系统实现；无 headless 开关、无 GUI 探测、不依赖 `obsidian` 二进制
- **跨平台：** macOS、Linux 官方支持；Windows 仅通过 WSL2 跑同一套 bash 脚本（不维护原生 PowerShell 业务逻辑）
- **多 Agent 安装：** Claude、Cursor、Codex、Gemini、Cline、Copilot 等

向量 / 语义搜索刻意延后，见 `docs/DEVELOPMENT.md`。

## 环境要求

- Bash（兼容 macOS 自带的 3.2）
- `find`、`awk`、`grep`、`mv`、`mktemp`；推荐 `rg`（可回退 `grep`）
- `jq` 仅在可选的 `--register-vault` 步骤需要；helper 本身不需要

Obsidian 是可选的：仅当你想用桌面端浏览 vault 时才装。helper 永不依赖 Obsidian
CLI，也不要求 Obsidian 在跑。

### Windows

Windows 仅通过 WSL2 支持。装好 WSL2 后，在 WSL shell 里跑同一套 bash 命令
（例如 `wsl ./scripts/memovault.sh ...`）。不提供也不维护原生 `.ps1` 实现。

## 快速开始

首次通过 [skills.sh](https://skills.sh) 全局安装到 Codex 时，先按[安装指南](docs/INSTALL.md#3-install)核验版本，再指定正式标签和技能名。
已有安装请按[升级说明](docs/INSTALL.md#8-upgrade)操作，以保留本机配置。

```bash
npx -y skills@1.11.0 add 'askdaddy/MemoVault-SKILL#v0.12.0' --skill memovault -g -a codex -y --no-config --no-telemetry
MM="$HOME/.agents/skills/memovault/scripts/memovault.sh"
"$MM" version
"$MM" preflight
"$MM" check-update
"$MM" upgrade --dry-run
```

确认后运行 `"$MM" upgrade` 升级到最新稳定版，或用 `--version 0.12.0` 指定版本。
维护者见[发版流程](docs/RELEASE.md)。需要初始化笔记库和注入规则时，可使用原生安装器。

```bash
# 从已验证的仓库副本安装，无参数时注入全部支持的 Agent
./install/install.sh
./install/install.sh --register-vault   # 可选：把 vault 注册进 Obsidian 仅供浏览
./install/install.sh --verify           # 只读检查安装结构
```

常用变体：

```bash
./install/install.sh --agent cursor
./install/install.sh --upgrade          # 升级到最新稳定版，保留本机配置
```

`--force-fs` 为兼容旧脚本保留，但已是 no-op：运行时永远为 shell，没有可强制
的东西。安装后重启终端与 agent。完整说明：`docs/INSTALL.md`。

## 日常用法（给 agent）

安装后的 helper：

```bash
MM="$HOME/.agents/skills/memovault/scripts/memovault.sh"

"$MM" preflight
"$MM" new travel "Trip Plan" --kind atom --tags trip --body "See [[City Guide]]"
"$MM" search "Trip Plan" --limit 10
"$MM" backlinks "Trip Plan"
"$MM" rename "Trip Plan" "Trip Plan 2026"   # 保留本地笔记引用
"$MM" promote "Trip Plan 2026"
```

移动单篇笔记用 `move`，改名用 `rename`。在 `brain/eng/Task.md` 中，
`[run](../ops/Runbook.md#part)` 和 `[[Runbook]]` 可以指向同一文件。
Task 移到 `eng/archive/` 后，相对路径会多一层 `../`。工具保护单行本地链接，
跳过代码和引用式语法。外部编辑器手动移动不经过这些检查。整理前暂停其他写入，
同名时用明确路径。若中断或回滚失败，请保留库内恢复目录并按
[恢复指南](SKILL.md#recovering-a-failed-move-or-rename) 逐项核对。

开发本仓库时用 `./scripts/memovault.sh`。

Agent 侧契约以 `SKILL.md` 为准。

## Always-on 记忆协议

注入到各 agent 的适配器会要求：

1. **召回**：任务开始时用 1–3 个辨识词 `recall`（失败再用 `search`）；flag 可写在查询前；命中且用到时先 `read` 再 `cite`；helper 按词 OR 匹配，默认跳过领域 MOC
2. **先提议再写入**：沉淀可复用知识；用户明确说「记一下 / remember this」则立即写
3. **蒸馏**：`distill` 或手写把 inbox/raw 提炼为 `atom` / `scenario`，带 `sources` 与 `[[raw-title]]`
4. **Skill SOP**：`brain/skills/` + `--kind skill`（体例见协议；vault templates 可选）
5. **健康度 / 功效**：适时 `health`。先读 `summary=`。优先响应
   `low_recall_hit_rate` / `wide_query` / `low_use` / `capture_after_miss` /
   `high_kind_other`；`cite_rate` 已 deprecated。
   不静默改库。

### 检查已安装的 Agent 协议

升级技能会保留 Agent 规则。`--verify` 只检查安装结构，旧协议也可能通过。
请使用与已安装技能版本一致、经核验的副本，确认安装器 `--help` 列出
`--check-protocol` 后，离线比对磁盘上的规则与随包模板。

```bash
./install/install.sh --check-protocol --agent codex
./install/install.sh --check-protocol --all
```

省略选择参数时检查全部 10 个目标。只使用一个 Agent 时建议指定名称。
请保留 `--check-protocol`，单独运行 `--all` 会安装适配器。

- 退出码 0 表示协议匹配（`current`）、Claude 内联副本匹配（`inline_current`）或 Pi、Trae 共享源可用（`native`）。
- 退出码 1 表示已知旧版（`stale`）、未识别的差异（`drift`）、缺失（`missing`）或受管块标记损坏（`invalid`）。
- 退出码 2 表示输入不安全、无法读取或比对、参数有误或参照资料异常。多个目标取最高退出码。

每行都标记 `runtime=unverified`，实际加载情况仍需在全新客户端会话中验证。
遇到 `stale` 请先查看[本机预览与回退步骤](docs/INSTALL.md#refresh-embedded-instructions)，
经确认后再单独更新。遇到 `drift` 请人工核对，保留本地定制。

### 可选的召回关联（v0.11.0，#3）

每个任务使用新的随机标识 T，每次召回分配新的 A。两段仅使用 ASCII 字母、数字、下划线或短横线。
例如 `recall --trace k72x.1 "travel dates"` 后，在 `read` 或 `cite` 的返回路径后加 `--trace k72x.1`。
示例标识不可复用。摘要足够时可直接引用，来源不清时省略标识。每个任务仍最多读取三篇笔记。

当前滚动 168 小时内，H 为返回候选的召回数，T 为其中可追踪的召回数。R、C 分别统计 T 中读过、
引用过候选的召回数。以 H/T/R/C 为 5/4/2/2 为例，`trace_coverage_rate`（T/H）为 80%，
`read_conversion_rate`（R/T）与 `cite_conversion_rate`（C/T）各为 50%。百分比向下取整，
分母为零显示 -1。旧 `use_rate` 仍按引用事件数除以全部召回数。漏传、重用或错传标识会影响归因，
缺少后续记录不能说明知识无用。

### 未命中诊断（v0.11.0，#4）

用 `"$MM" misses --limit 5` 在本机查看排行，默认最多 10 个键。明细包含查询，禁止直接贴入共享报告。
单次未命中、持续未命中、既命中又未命中分开显示。旧键将空格替换为下划线，新键保留词边界。
两类键分别统计。键有混合结果并不能说明发生过重试。

例如 `recall "rail dates" --trace k72x.1` 未命中后，执行
`recall "rail" --trace k72x.2 --after-miss k72x.1`。若仍未命中，可执行
`search "rail" --trace k72x.3 --after-miss k72x.2`。只关联直接来源。
获准的 `new` 和 `append` 也可带同一对选项，保留一次重试、查重与用户授权规则。
旧 `capture_after_miss_7d` 仍按时间或词重叠推断。未命中 9 次中若有 1 次缺键，
剩余 8 次分属 4 个键，则额外重复 4 次。重复本身不能证明调用无效。

## 测试

端到端 harness（隔离临时 vault，绝不写 `~/.agent-memo-vault`）：

```bash
./scripts/e2e/run.sh            # 官方门禁：单阶段 shell，不需要 Obsidian
```

`--fs-only` 保留为兼容别名（no-op）；`--cli-only` 已移除。
Agent 编排 skill：`skills/testing-memovault/SKILL.md`
设计规格：`docs/superpowers/specs/2026-08-04-shell-only-runtime-design.md`（§8 取代
2026-08-03 的双模式门禁）。

## 文档索引

| 文档 | 用途 |
|---|---|
| `AGENTS.md` | 项目章程与命名合同 |
| `SKILL.md` | 面向 agent 的 skill 定义（唯一真源） |
| `CHANGELOG.md` | 面向人的版本发布记录 |
| `docs/INSTALL.md` | 安装、校验、升级、卸载 |
| `docs/ARCHITECTURE.md` | 单 shell 分层与数据流 |
| `docs/CLASSIFICATION.md` | 领域、热度与 memory kinds |
| `docs/CLI-REFERENCE.md` | 可选的 Obsidian CLI 参考（人用；非运行时依赖） |
| `docs/DEVELOPMENT.md` | 扩展适配器 / 阶段 / e2e 指针 |
| `docs/RIPER.md` | 规格驱动变更记录 |
| `docs/health-reports/` | 记忆库例行自检报告（`README.md` 为格式与生成规则） |

## 硬约束

- 文件、注释、文档、脚本、笔记内容均禁止 emoji
- 绝不写入 `$AGENT_MEMO_VAULT` 之外
- 删除或批量移动前必须征得用户确认

## 许可证

[MIT](LICENSE) — Copyright (c) 2026 Seven Chan
