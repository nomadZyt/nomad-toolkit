---
name: codex-dual-workflow
description: >-
  Antigravity（Gemini Swarm）与本机 Codex CLI（主力）/ Claude Code CLI（额度耗尽或故障自动降级，沿用用户已配默认模型）的 Rex 可见化分层协同研发工作流。
  核心升级为「双模型独立出方案 → Gemini 融合对比 → 用户亲自拍板」闭环：Stage 1 由 Gemini 默认模型与 Codex `gpt-6.3-astra`（`ultra` 推理等级，Rex 同 Tab 只读可见分屏；异常时降级 Claude 只读分屏）真正并行独立出方案，Stage 2 由 Gemini 主控深度对比融合两份方案并提交 Gate 1 由用户拍板定案，随后进入分层并行开发与自动 Review 闭环。
  当用户要求使用“双模型流程”、“双方案流程”、“Codex 协同开发”、“让 Gemini 在 Rex 分屏里开多个 Codex/Claude 并行改项目”，
  或 Codex 没有额度/出现故障需要自动替换为 Claude Code CLI 执行方案/后端任务并完成端到端开发与自动 Review 时激活本技能。
  可见化铁律：严禁将 Codex/Claude 作为隐藏后台 task 启动，也严禁擅自新建独立标签页；必须在当前项目所在的同一个 Rex 标签页（Window）内通过 `rex split` 打开带名字的可见分屏启动执行器（并在 Stage 0 使用 `rex window rename` 将当前 Tab 重命名为简短任务名），
  支持单路或多路按文件/目录互斥并行（高冲突场景配合独立 git worktree），并在 Codex 无额度、限流、鉴权或服务异常时安全无缝降级切换至本机 Claude Code CLI（同样留在当前 Tab 分屏内），与 Gemini Swarm（默认模型规划融合、前端、独立 Review）闭环协作。
---

# Antigravity (Gemini Swarm) × Codex / Claude Code · Rex 可见化双方案协同研发工作流

当前主会话作为 **总调度官（Coordinator）+ 双方案融合官 + 最终放行仲裁者**（使用 **Gemini 默认模型**），在方案阶段采用 **双模型独立并行出方案（Gemini 默认模型 ∥ Codex `gpt-6.3-astra` + `ultra`）→ Gemini 深度对比融合 → 用户亲自拍板（Gate 1）** 机制；确认定稿后，由 Gemini Swarm 负责前端 UI 与独立代码审查，并通过 **Rex CLI** 在当前项目所在的**同一个 Rex 标签页（Window）**内重命名当前 Tab、开启**可见分屏（`rex split`）**调度 1 个或多个本机编码执行器（**主力：`codex` CLI**；**自动降级：`claude` CLI（Claude Code，沿用用户已配置的默认模型）**）执行服务端或分模块并行开发，让方案碰撞与编码实现全程对用户完全透明、同屏对照、可随时介入，且在 Codex 额度耗尽或异常时不阻塞交付。

---

## 一、Rex 架构心智模型与硬性红线

### 1. Rex 层级、Tab 重命名与会话归属（严禁混淆）

- **层级关系**：`Session`（项目级分组，对应 1 个项目） → `Window`（侧边栏中的 **Tab 标签页**） → `Block`（当前标签页内的**分屏**）。
- **1 项目 = 1 Rex Session；1 任务 = 当前同一个 Tab 内分屏**：
  - 在当前项目目录启动的 Gemini 继续使用本项目自己的对话与当前 Tab（`$REX_BLOCK` 所在的 `Window`）；
  - 所有 Codex / Claude 执行器**默认一律在当前 Tab 内通过 `rex split` 分屏展示**，让用户同屏直观看全过程；**严禁擅自用 `rex window new` 或 `rex run` 新建独立 Tab**（仅当用户显式要求开新标签页时才允许）。
- **Session 不改名，但当前 Tab（Window）必须改名**：
  - **禁止改 Session 名**：严禁私自 `rex session rename` 重命名当前 Rex Session（保留用户的项目分组名）；
  - **必须改当前 Tab 名**：进入 Stage 0 明确需求后（最迟在首次 `rex split` 开屏前），**必须**通过 `rex whoami --json` 拿到当前 `window_id`，并执行 `rex window rename "$WINDOW_ID" "<简短任务名>"`，避免侧边栏一直显示默认的 `Antigravity ~` / `Claude`（Rex 在 Window 名为自动生成的 `Window <hex>` 时会回退显示进程名）。
- **其他禁止越界操作**：
  - 严禁把 Rex Session 理解成 Gemini 桌面端的文件夹或笔记本；
  - 严禁修改 `~/.config/rex/init.lua` 或 `~/.claude/settings.json`；
  - 严禁新建无关的外部 Session。

### 2. 官方 Rex 指南与环境前置检测（每次必做）

官方 `rex skill setup` 目前不为 Gemini 自动安装说明。在执行任何 Rex 分屏操作前，必须依次完成：

1. **读取当前版本真实说明**（注意：默认沙箱可能因无权访问 `~/Library/Application Support/rex/server.sock` 报 `operation not permitted`，需具备访问本地 Rex 服务的权限）：
   ```sh
   rex skill show
   ```
   始终以本机 `rex skill show` 与 `rex COMMAND --help` 打印的真实参数为准，严禁套用 tmux 参数或臆造标志位。
2. **确认当前是否在 Rex 内**：
   ```sh
   rex whoami --json
   ```
   - 同时核对环境变量 `$REX_BLOCK` 与返回值中的 `session_id`、`window_id`、`block_id`。
   - **若当前不在 Rex 内**（`$REX_BLOCK` 未设置且 `rex whoami --json` 未绑定有效会话，或 Rex 服务不可达）：**立即如实向用户说明“当前不在 Rex 环境中，无法控制可见分屏”**，严禁假装已开分屏。询问用户是否切回 Rex 终端运行，或是否显式授权退回非 Rex 模式（非 Rex 兜底脚本同样支持 `--engine auto` 自动降级 Claude Code）。

### 3. 模型矩阵与双引擎职责边界

| 阶段 / 角色 | 执行载体 | 固定 / 推荐模型配置 | 说明 |
| :--- | :--- | :--- | :--- |
| **Stage 1 · 方案 A（Gemini 线）** | Swarm `gemini-planner`（复杂需求可并行加 `risk-auditor`） | **Gemini 默认模型**（`swarm add` **不传 `model`**，完整继承当前主会话默认模型） | 独立只读调研源码并输出 `01_gemini_plan.md`；与 Codex 方案线互不剧透、并行出稿 |
| **Stage 1 · 方案 B（Codex 主力线）** | **Rex 可见只读分屏 `codex-plan`** | 显式 **`-m gpt-6.3-astra -c 'model_reasoning_effort="ultra"'`** + **`-s read-only`** | 独立只读深度推演并输出 `01_codex_plan.md`；强制只读锁死，严禁改代码，严禁隐藏后台运行 |
| **Stage 1 · 方案 B（降级替代线）** | **Rex 可见只读分屏 `claude-plan`** | **不传 `--model` / `--effort`**，完整沿用 `~/.claude/settings.json` 默认模型，锁定 `--permission-mode plan` | 当 Codex 无额度、限流、鉴权或服务异常时自动替代出第二份异构只读方案 `01_claude_plan.md` |
| **Stage 2 · 双方案融合定稿** | 主控 `coordinator` | **Gemini 默认模型**（当前主会话自身） | 客观对比两份独立方案的共识与分歧，取长补短融合输出 `02_final_plan.md`，提交 **Gate 1 由用户亲自拍板** |
| **Stage 3/4 · 前端开发**（UI 原型 + 联调） | Swarm `frontend` | 默认继承主会话模型（或按需指定 `gemini-4-neon-high`） | 独占全部前端代码，Gate 2 后原会话续做联调 |
| **Stage 4/5 · 后端/模块编码（主力）** | **Rex 可见分屏中的 `codex`** | 默认沿用 `~/.codex/config.toml`（兼顾编码速度与额度；必要时显式 `-m` / `-c` 覆盖） | 首选编码执行器；全程同 Tab 可见，严禁作为隐藏后台 task 启动 |
| **Stage 4/5 · 后端/模块编码（降级/直用）** | **Rex 可见分屏中的 `claude`** | **不传 `--model` / `--effort`**，完整沿用 `~/.claude/settings.json` 已配置的默认模型与网关 | 当 Codex 无额度、限流、认证失败、服务异常或用户显式指定时无缝替换；严禁硬编码模型名覆写用户配置 |
| **Stage 5 · 独立审查验收** | Swarm `verifier` | 默认继承主会话模型（或按需指定 `gemini-4-neon-high`） | 只读审查 + 实测确定性命令，不直接改业务代码 |

> **只读与职责边界保护**：Stage 1 方案阶段各方**严禁修改任何业务仓库文件**（Codex 强制 `-s read-only`，Claude 强制 `--permission-mode plan`，Gemini 仅只读）；Stage 1 仅开启 1 路只读方案分屏（`codex-plan` / `claude-plan`），且**不强迫编码阶段也使用 `ultra`**（编码阶段默认沿用 `~/.codex/config.toml` 以兼顾效率）。如涉及前端 UI，后端编码执行器严禁触碰前端目录与样式文件（除非用户在纯重构/多模块任务中显式分配了前端模块）。

### 4. 工作流硬性红线

1. **双人工确认门禁（用户亲自拍板铁律）**：
   - **Gate 1（必选）**：必须先完成 **Gemini 默认模型 ∥ Codex `gpt-6.3-astra (ultra)` 双模型独立出方案**，再由 Gemini 主控输出含对比表、取舍理由与待决策项的融合版《最终技术方案》（含选定编码执行器 `codex`/`claude`、并行任务分片、目录白名单与 Worktree 决策）并附双原始方案链接，**必须暂停交由用户亲自确认拍板**；未经用户明确确认严禁进入 Stage 3 / Stage 4 修改任何代码或开屏编码。
   - **Gate 2（仅含前端 UI 时）**：Swarm `frontend` 完成真实 UI 原型与静态 Mock 后**必须暂停等待用户确认视觉与交互**，再进入联调与后端开发。
   - Gate 确认之后，**开发 →（异常时自动降级 Claude）→ Review → 自动返工**全程自动闭环。
2. **过程 100% 同屏可见 & Tab 必重命名**：
   - 无论 Stage 1 双方案起草还是 Stage 4/5 编码开发，严禁在 Rex 环境下用内部 `run_command` 静默后台调用 `codex_bridge.sh plan/exec` 隐藏 Codex 或 Claude 过程。
   - **默认一律在当前 Tab 内用 `rex split -b ...` 分屏展示**，严禁擅自使用 `rex window new` 或 `rex run` 把 Codex/Claude 开到单独的新 Tab 中；新建分屏默认加 `--focus=false`，不打断用户当前焦点。
   - 必须在 Stage 0（最迟开屏前）对当前 Tab 执行 `rex window rename "$WINDOW_ID" "<简短任务名>"`，确保侧边栏清晰可辨识。
3. **并行防覆盖 & 降级防双写铁律**：
   - 多路并行必须按**互斥文件/目录白名单**拆开；高冲突共享文件前置锁定；涉及同文件冲突或共享构建产物竞争时启用独立 **Git Worktree**。
   - **降级前必须先止损**：从故障 Codex 切换到 Claude Code 前，必须确认原 Codex 分屏进程已停止（或发送 `Ctrl+C` 中断），严禁两个执行器同时写同一工作目录！
4. **Swarm 精简与及时回收**：
   - 仅按当前阶段所需添加 worker，阶段结束后及时 `swarm{action:"kill"}` 回收规划 worker；`frontend` 在 Gate 2 期间保持 `waiting`（零消耗），待全绿后再回收。
   - 首次调用 `swarm{action:"add"}` 的当轮尚无看板工具，结束后直接等待回调，切勿在首轮轮询。
5. **返工熔断、双引擎熔断与零仓库污染**：
   - Review 返工每条线严格上限 **3 轮**（或连续 2 轮同一问题零进展即熔断汇报）。
   - 若 Codex 与 Claude Code **双双不可用**（如均无额度或网络中断），立即熔断停止并如实向用户汇报现场，严禁伪造执行结果。
   - 所有方案草稿、任务 Prompt、结项汇总、抓取日志统一存放在 `<ArtifactDir>/codex-workflow/<run_id>/`（无 Artifact 目录时用 `/tmp/codex-dual-workflow/<run_id>/`），**禁止写入业务仓库**。

---

## 二、Rex 调度标准操作手册（Codex 主力 + Claude Code 降级）

### 2.0 开屏前必做：重命名当前 Tab（Window）

在 Stage 0 明确用户需求后（最迟在执行第一条 `rex split` 之前），先锁定当前窗口 ID 并重命名当前 Tab（严禁 `rex session rename`）：
```sh
WINDOW_ID=$(rex whoami --json | jq -er '.window_id')
# 检查当前窗口标签：若为自动生成的 "Window xxxxxxxx" 或泛化名（如 Claude / Codex / shell），必须重命名为本次简短任务名
rex window rename "$WINDOW_ID" "<简短任务名>"
```
- **命名规范**：简明扼要概括本次开发主题（如 `会员导出接口`、`登录态修复`、`order-refactor`），避免用 `Claude`、`Codex`、`Antigravity` 等无区分度的通用名。
- 若用户已手工给当前 Tab 起了明确的任务名，则保留不覆盖；若后续需求方向大变，可同步更新 Tab 名。

---

### 2.1 Stage 1 专属：双方案只读可见分屏（Codex `gpt-6.3-astra` + `ultra` / 降级 Claude）

Stage 1 方案起草是一次性**只读深度推理**任务，**首选在当前 Tab 内使用 `--keep-open` 非交互只读可见分屏**：
- **三大优势**：① 在当前 Tab 右侧实时直播推理过程，100% 同屏可见；② `-s read-only` 强制锁死只读沙箱，零改代码风险；③ 通过 `-o "$RUN_DIR/01_codex_plan.md"` 由 CLI 原生无损写出完整 Markdown 方案（不受只读沙箱对 `$RUN_DIR` 的写入限制），跑完自动退出并可用 `rex wait` 精确协同与检测异常降级。

#### P1. 主力方案分屏：`codex-plan`（显式锁定 `gpt-6.3-astra` + `ultra`）
```sh
# 先将「模板 1B」写入 $RUN_DIR/01_codex_plan_prompt.md
# 若 PROJECT_DIR 不是 Git 仓库，在 codex exec 参数中追加 --skip-git-repo-check
created_plan=$(rex split -b "$REX_BLOCK" --split=right --focus=false --keep-open --env PATH \
  -c "$PROJECT_DIR" --label codex-plan --json -- \
  sh -c "exec codex exec -C '$PROJECT_DIR' -s read-only --ephemeral -m gpt-6.3-astra -c 'model_reasoning_effort=\"ultra\"' -o '$RUN_DIR/01_codex_plan.md' - < '$RUN_DIR/01_codex_plan_prompt.md'")
pane_plan=$(printf '%s' "$created_plan" | jq -er '.block_ids[0]')
```

#### P2. 降级方案分屏：`claude-plan`（仅当 Codex 无额度/不可用或用户显式指定时）
```sh
# 完整沿用 ~/.claude/settings.json 默认模型，严禁传 --model / --effort，锁定 --permission-mode plan 只读
created_plan=$(rex split -b "$REX_BLOCK" --split=right --focus=false --keep-open --env PATH \
  -c "$PROJECT_DIR" --label claude-plan --json -- \
  bash -o pipefail -c "claude -p --permission-mode plan < '$RUN_DIR/01_codex_plan_prompt.md' | tee '$RUN_DIR/01_claude_plan.md'")
pane_plan=$(printf '%s' "$created_plan" | jq -er '.block_ids[0]')
```

#### P3. 等待完成、校验产物与自动降级
```sh
# ultra 深度推理可能耗时较长，等待窗口建议给足（如 15m）
rex wait "$pane_plan" --for 15m --json
rex block call -b "$pane_plan" process
```
- 检查 `last_exit == 0` 且 `$RUN_DIR/01_codex_plan.md` 非空 → 立即读取与 Gemini 方案进入 Stage 2 融合；
- 若 `codex-plan` 非零退出或输出文件为空：立即用 `rex capture -b "$pane_plan" --trim --unwrap | /Users/user/.gemini/config/skills/codex-dual-workflow/scripts/codex_bridge.sh classify` 核查；命中额度/限流/鉴权/服务异常时，**立即在当前 Tab 内以 `claude-plan`（P2）接力出第二份只读方案**并向用户播报；若 `claude-plan` 亦失败，触发双引擎熔断并询问用户是否改为仅由 Gemini 单边出方案。
- **分屏复用/整理**：Gate 1 确认期间保留 `codex-plan`（或 `claude-plan`）分屏方便用户回看；进入 Stage 4 编码阶段若当前 Tab 分屏较拥挤，可在确认方案已完整落盘后按需关闭已退出的只读规划屏（`rex block close "$pane_plan"`）再腾出空间给编码分屏。

---

### 2.2 编码方式 A（默认推荐）：当前 Tab 内交互式可见分屏

适用于绝大多数场景：全程与 Antigravity **同 Tab 分屏对照**、用户随时可切屏干预、Review 返工直接在原分屏续聊（零上下文丢失）。

> **同 Tab 分屏铁律**：无论 1 路、2 路、3~4 路，还是 Codex 降级为 Claude，**一律在当前 Tab 内使用 `rex split` 拆分网格**，严禁擅自调用 `rex window new` 或 `rex run` 创建独立标签页（除非用户明确要求新开标签页）。
> **PATH 防坑**：`rex split` 默认通过 login shell 启动命令且**不加载 `~/.zshrc`**；为了避免 nvm 等路径下的 `claude` / `codex` 找不到，开屏时统一加 `--env PATH`（或直接传入 `codex_bridge.sh check` 解析出的绝对路径）。

#### A1. 主力执行器：`codex` 同 Tab 分屏命令
```sh
# 第 1 路（在当前 Antigravity 分屏右侧拆分；加 --no-alt-screen 保留滚动历史）
created=$(rex split -b "$REX_BLOCK" --split=right --focus=false --env PATH \
  -c "$WORK_DIR" --label codex-api --json -- \
  codex --no-alt-screen)
pane_api=$(printf '%s' "$created" | jq -er '.block_ids[0]')

# 第 2 路（如需要，在第 1 路下方拆分，仍在当前 Tab 内）
created2=$(rex split -b "$pane_api" --split=below --focus=false --env PATH \
  -c "$WORK_DIR" --label codex-db --json -- \
  codex --no-alt-screen)
pane_db=$(printf '%s' "$created2" | jq -er '.block_ids[0]')

# 第 3~4 路（如需要，继续在当前 Tab 内以已有右侧分屏为锚点 --split=below / --split=right 拆成网格，严禁 rex window new）
```

#### A2. 降级/直用执行器：`claude`（Claude Code）同 Tab 分屏命令
当 Codex 无额度/不可用或用户直接指定 Claude Code 时使用：
- **核心原则**：
  - **严禁单独新建 Tab**：必须用 `rex split -b "$REX_BLOCK"`（或紧邻原故障分屏 `rex split -b "$codex_pane" --split=below`）留在当前 Tab 内分屏展示，**绝不用 `rex window new` 或 `rex run`**；
  - **绝不传 `--model` / `--effort`**（除非用户显式要求临时切模型），完整沿用用户 `~/.claude/settings.json` 已配置好的默认模型与网关；
  - 附加 `--env PATH` 确保 nvm 安装的 `claude` 在 login shell 下可直接找到；
  - 附加 `--settings '{"tui":"default"}'`：仅对当前分屏禁用 fullscreen 替代屏（不修改用户配置文件），确保 `rex capture` 能完整抓取滚动输出；
  - 附加 `--permission-mode auto`（沿用用户 `~/.claude/settings.json` 中的 `autoMode` 策略）与 `-n "claude-<模块名>"` 便于辨识。
```sh
# 第 1 路（在当前 Antigravity 分屏右侧拆分，与主控同 Tab 分屏展示）
created=$(rex split -b "$REX_BLOCK" --split=right --focus=false --env PATH \
  -c "$WORK_DIR" --label claude-api --json -- \
  claude -n "claude-api" --permission-mode auto --settings '{"tui":"default"}')
pane_api=$(printf '%s' "$created" | jq -er '.block_ids[0]')

# 第 2 路（如需要，在第 1 路下方拆分，仍在当前 Tab 内）
created2=$(rex split -b "$pane_api" --split=below --focus=false --env PATH \
  -c "$WORK_DIR" --label claude-db --json -- \
  claude -n "claude-db" --permission-mode auto --settings '{"tui":"default"}')
pane_db=$(printf '%s' "$created2" | jq -er '.block_ids[0]')

# 第 3~4 路（如需要，继续在当前 Tab 内以已有分屏为锚点拆分网格，严禁 rex window new）
```

#### A3. 确认就绪并下发任务（Codex / Claude 通用）
1. 将详细任务说明写入 `$RUN_DIR/<label>_prompt.md`（避免命令行多行粘贴与引号转义错乱）。
2. 先执行 `rex capture -b "$pane_id" --trim` 确认 CLI TUI 已初始化完成并出现输入提示符：
   - 若 Claude 首次进入某新目录出现 **Workspace Trust 信任确认弹窗**，不要盲目发业务指令，先如实提示用户切屏确认（或经用户授权发送对应按键）。
3. **发送并回车提交**（本机 Rex 1.0.1 的 `rex send` **不支持 `--submit`**，必须配合 `rex send-key enter`）：
   ```sh
   rex send -b "$pane_id" "请完整阅读并严格执行 $RUN_DIR/${label}_prompt.md 中的全部任务与范围红线，完成后按格式输出总结并同步写入 $RUN_DIR/${label}_result.md。" && \
     rex send-key -b "$pane_id" enter
   ```
   *(若未来升级的 Rex 版本经 `rex send --help` 实测新增 `--submit`，再以该版本帮助为准。)*

#### A4. 轮询抓取与状态判定（严禁用 `rex wait`）
- 交互式 `codex` / `claude` 做完一轮后**进程不会退出**，严禁使用 `rex wait` 判定本轮完成。
- 应每隔适度时间（如 15~30 秒，优先用定时器 `schedule` 而非 shell `sleep` 循环空转）读取分屏尾部输出，并同时检查结项文件 `$RUN_DIR/${label}_result.md`：
  ```sh
  rex capture -b "$pane_id" --trim --unwrap | tail -n 120
  ```
- 根据屏幕与文件状态明确区分 **5 种状态**：
  1. **仍在执行**：正在思考、读文件、编辑、运行命令，或连续两次抓取内容仍在增长 → 继续等待。
  2. **等待用户确认/审批**：出现权限/命令审批、目录信任确认或交互提问 → **立即向用户汇报具体分屏名与阻塞内容**，请用户切屏确认。
  3. **本轮已完成**（双信号确认更稳妥）：终端已输出 `[TASK_DONE:<label>]`（或已生成含该标记的 `$RUN_DIR/${label}_result.md`）且屏幕回到空闲输入提示符，间隔复抓无新增变化 → 标记该分屏本轮完成。
  4. **Codex 命中额度/故障异常（触发降级！）**：若当前为 `codex` 分屏且屏幕出现额度耗尽、限流、认证失效、连接失败或进程异常退出（`last_exit != 0`），立即用分类脚本核验：
     ```sh
     rex capture -b "$pane_id" --trim --unwrap | \
       /Users/user/.gemini/config/skills/codex-dual-workflow/scripts/codex_bridge.sh classify
     ```
     若 `should_fallback: true` 或进程非零崩溃，**立即按 2.4 节协议无缝降级至 Claude Code CLI**！
  5. **Claude 亦不可用 / 异常退出**：通过 `rex block call -b "$pane_id" process` 核实 `last_exit` 与报错输出；若已处于降级后的 Claude 分屏且同样不可恢复报错，触发**双引擎熔断**并如实向用户汇报。

#### A5. Stage 5 Review 返工（原分屏无缝续聊）
直接将本轮针对该分片的 P0/P1 问题写入 `$RUN_DIR/05_review_r${round}_${label}.md`，向**同一个可见分屏 `$pane_id`** 发送指令原地返工（Codex 与 Claude 命令一致）：
```sh
rex send -b "$pane_id" "请阅读 $RUN_DIR/05_review_r1_${label}.md 并逐项修复其中的 P0/P1 问题，重跑验收命令后按格式汇报结果并写入 $RUN_DIR/${label}_r1_result.md。" && \
  rex send-key -b "$pane_id" enter
```
> 若返工期间原 Codex 分屏发生额度耗尽或故障，同样按 2.4 节立即新开 `claude-<模块名>` 分屏接力修复，无需中断 Review 闭环。

---

### 2.3 编码方式 B（可选）：非交互可见分屏 + `--keep-open` + `rex wait`

适用于边界完全固定、无需中途交互的一次性批处理子任务，进程结束会自动退出，可精确用 `rex wait` 等待。

- **Codex 非交互分屏**（仍在当前 Tab 内 `rex split`）：
  ```sh
  created=$(rex split -b "$REX_BLOCK" --split=right --focus=false --keep-open --env PATH \
    -c "$WORK_DIR" --label codex-api --json -- \
    sh -c "exec codex exec -C '$WORK_DIR' -s workspace-write -o '$RUN_DIR/codex-api_out.md' - < '$RUN_DIR/codex-api_prompt.md'")
  pane_id=$(printf '%s' "$created" | jq -er '.block_ids[0]')
  ```
- **Claude Code 非交互分屏**（仍在当前 Tab 内 `rex split`，不覆写模型，用 `pipefail` 保留真实退出码）：
  ```sh
  created=$(rex split -b "$REX_BLOCK" --split=right --focus=false --keep-open --env PATH \
    -c "$WORK_DIR" --label claude-api --json -- \
    bash -o pipefail -c "claude -p --permission-mode auto < '$RUN_DIR/claude-api_prompt.md' | tee '$RUN_DIR/claude-api_out.md'")
  pane_id=$(printf '%s' "$created" | jq -er '.block_ids[0]')
  ```
- **等待退出并核查结果**：
  ```sh
  rex wait "$pane_id" --for 10m --json
  rex block call -b "$pane_id" process
  rex capture -b "$pane_id" --trim --unwrap | tail -n 120
  ```
  - 若 Codex 方式 B 进程非零退出或 `classify` 判定命中额度/故障，直接按 2.4 节改用 Claude Code 重跑/接力；
  - 注意：`--keep-open` 进程退出后的分屏已无法再接收输入；多轮返工优先使用方式 A。

---

### 2.4 Codex → Claude Code 全链路自动降级协议

#### 触发条件（满足任一即触发）
1. **前置触发（Stage 0 / 用户声明）**：
   - 用户明确说“Codex 没额度了 / 直接用 Claude Code”；
   - 或 Stage 0 运行 `codex_bridge.sh check` / `check --probe` 返回 `recommended_engine: "claude"`（Codex 未安装、未登录或探活失败，且 Claude 可用）。
2. **方案期触发（Stage 1）**：
   - 只读方案分屏 `codex-plan`（`gpt-6.3-astra` + `ultra`）执行失败或命中额度/限流/鉴权/服务异常（`classify` 返回 `should_fallback: true` 或 `last_exit != 0` 且无有效方案产物），自动在当前 Tab 内切换至只读可见分屏 `claude-plan`（`--permission-mode plan`，沿用用户默认模型）完成方案 B。
3. **运行期触发（Stage 4）**：
   - Codex 分屏输出命中额度/限流/鉴权/服务异常（`usage limit`、`insufficient_quota`、`429`、`rate limit`、`hit your limit`、`401/403`、`500/502/503`、`stream disconnected` 等，可由 `codex_bridge.sh classify` 确认）；
   - 或 Codex 进程异常崩溃退出（`last_exit != 0` 且非用户主动中断）。
4. **返工期触发（Stage 5）**：
   - Stage 4 由 Codex 完成，但 Stage 5 返工指令发出后 Codex 额度耗尽或异常。

#### 安全无缝交接 SOP（运行期 / 返工期必做 5 步）
1. **先停旧进程（严禁并发双写）**：
   - 通过 `rex block call -b "$codex_pane" process` 确认原 Codex 是否仍在运行；如未退出，发送 `rex send-key -b "$codex_pane" ctrl+c` 中断并二次确认进程已停或回到空闲态。
   - **保留原故障 Codex 分屏**（不擅自关闭），方便用户核查原始报错现场。
2. **盘点工作区半成品现场**：
   - 执行 `git -C "$WORK_DIR" status --short` 与 `git -C "$WORK_DIR" diff --stat`：
     - **情况 A（无任何代码改动）**：直接复用原 `$RUN_DIR/<orig_label>_prompt.md`，仅将分屏名切换为 `claude-<模块名>`；
     - **情况 B（已有部分半成品改动）**：参照 [prompt-templates.md](./references/prompt-templates.md)「**模板 3C：Codex 故障降级交接**」生成 `$RUN_DIR/claude-<模块名>_prompt.md`，附上原任务要求 + 当前 `git status/diff --stat` 摘要，要求 Claude 先核查保留正确改动、补齐缺口并完成全量验收。
3. **在当前 Tab 内分屏打开 Claude Code 接管（严禁新建独立 Tab）**：
   - **必须**在当前 Tab 内以原故障屏 `$codex_pane` 为锚点分屏启动（`rex split -b "$codex_pane" --split=below --focus=false --env PATH -c "$WORK_DIR" --label claude-<模块名> --json -- claude -n "claude-<模块名>" --permission-mode auto --settings '{"tui":"default"}'`），**严禁使用 `rex window new` 或 `rex run` 新开独立 Tab**，且**绝不覆写默认模型**；
   - 若当前 Tab 内分屏数已较多，可先将故障屏日志落盘至 `$RUN_DIR/<orig_label>_failed.log` 备份，再在接管分屏稳定后关闭失效的 Codex 死屏（`rex block close "$codex_pane"`），保持当前 Tab 整洁同屏可见。
4. **第一时间向用户播报降级事实**：
   - 明确说明：触发原因（如 Codex 额度耗尽/限流/退出码）、原分屏名、工作区半成品状态、新接管的 `claude-<模块名>` 分屏名。
5. **多路并行账号级联动**：
   - 若 `classify` 返回 `account_wide: true`（如 `quota` / `rate_limit` / `auth`），说明同账号下其余 Codex 分屏也会撞墙：
     - 尚未启动的 Codex 分片直接改用 `claude-<模块名>` 启动；
     - 正在运行中的其他 Codex 分屏立即抽检 `rex capture`，一旦报错立即同步执行上述 1~4 步降级，避免白等超时。

---

## 三、多路并行防覆盖与 Git Worktree 规范

同一个项目需要同时改多处时，无论使用 Codex 还是 Claude Code（或混合接力），都必须严格遵守三层防冲突机制：

1. **按文件/目录互斥切分（默认首选）**：
   - 每个分屏按 `<engine>-<模块名>` 清晰命名（如 `codex-api` / `claude-api`、`codex-db` / `claude-db`）。
   - 在《最终技术方案》中明确每个分屏的**独占文件/目录白名单**，并在各自 Prompt 中显式列出**其他并行分屏正在修改的禁止区域**。
2. **共享高冲突文件前置锁定**：
   - `package.json`、`go.mod`、lockfile、全局路由注册表、`openapi.yaml`、`shared/types.ts` 等共享文件，**禁止多路同时改**。
   - 在并行开屏前由主控或单路先改完锁定，或延后到并行任务收口后由单方统一接线。
3. **何时必须使用独立 Git Worktree**：

| 场景特征 | 推荐策略 | 操作方式 |
| :--- | :--- | :--- |
| 各分屏目录/文件完全互斥，且构建/测试不互相抢占缓存或数据库 | **同工作区硬隔离（不用 Worktree）** | 零合并成本，多模块与前端联调立即可见 |
| 多路会改到同一批文件、共享配置或 lockfile | **启用独立 Git Worktree** | 避免写覆盖与脏 diff |
| 多路并发跑会相互覆盖产物/锁资源的命令（`build`、`db migrate`、依赖安装） | **启用独立 Git Worktree** | 隔离文件系统与构建状态 |
| 大规模并行重构，需每路独立跑通单测后再按序合并 | **启用独立 Git Worktree** | 主控显式建树，各自独立验收后合并回主分支 |

- **Worktree 实操规范**：
  - 优先由主控显式建树（分支与路径清晰可控）：
    ```sh
    git -C "$PROJECT_DIR" worktree add "../$(basename "$PROJECT_DIR")-wt-api" -b "worker/api-$RUN_ID"
    ```
  - 开屏时通过 `-c "<worktree_dir>"` 指定对应目录（若途中发生 Codex → Claude 降级，Claude 接管**同一个 `<worktree_dir>`**，零重建成本）；
  - 全部并行分屏自测通过后，在 Stage 5 审查前由主控按既定顺序合入主工作分支，解决潜在冲突，并在收口阶段经用户确认后清理临时 worktree。

---

## 四、六阶段标准执行流程

开始前先确定 `PROJECT_DIR`（当前工作区根目录；若未打开工作区则先向用户确认项目绝对路径）和本次运行目录 `RUN_DIR`（`<ArtifactDir>/codex-workflow/<run_id>`）。

### Stage 0：环境确认、双引擎探测与范围判定
1. 快速核对 `PROJECT_DIR` 与 `git -C "$PROJECT_DIR" status --short`（记录起始基线）。
2. 运行 `rex skill show` 加载当前 Rex 官方指南，并运行 `rex whoami --json` 验证当前处于 Rex 会话中并拿到 `window_id`（若不在 Rex 内，立即停止假设分屏能力并如实告知用户）。
3. **重命名当前 Tab（Window）**：明确需求主题后，立即执行 `rex window rename "$WINDOW_ID" "<简短任务名>"`（仅当当前标签为默认 `Window <hex>` 或泛化名时覆盖；严禁 `rex session rename`）。
4. 判定本次需求边界：
   - 标记 `HAS_FRONTEND = true / false`、`WORKER_LANES`（0 / 单路 / 多路并行）；
   - 自动判定方案复杂度（并在首轮告知用户）：
     - **复杂（`COMPLEX`）**：跨模块/前后端深度联动、核心表结构变更、架构重构、并发/鉴权/资金高风险链路，或用户显式指定；
     - **一般（`STANDARD`）**：常规 CRUD、单页面/单模块需求、接口扩展或边界清晰的 Bugfix。
5. **双引擎可用性检测与选型（`ACTIVE_ENGINE`）**：
   - 运行环境检查脚本（若用户未明确说明 Codex 无额度且担心额度耗尽，可加 `--probe` 做一次极简只读探活）：
     ```sh
     # 常规快速检查（同时核查 codex + claude 配置与登录态）
     /Users/user/.gemini/config/skills/codex-dual-workflow/scripts/codex_bridge.sh check

     # 可选：带真实额度探活（在非沙箱/联网可用环境下精确识别 Codex 是否真有额度）
     /Users/user/.gemini/config/skills/codex-dual-workflow/scripts/codex_bridge.sh check --probe
     ```
   - 选型规则：
     - 用户显式指定“Codex 没额度 / 用 Claude Code” → 直接锁定 `ACTIVE_ENGINE = claude`；
     - 否则采纳 `recommended_engine`（Codex 正常则 `codex`，Codex 缺失/未登录/探活失败且 Claude 可用则自动切 `claude` 并向用户说明原因；若返回 `none` 则立即熔断提示用户修复认证/额度）。
6. 为 Swarm 命名：`swarm{action:"title", title:"<简短需求名>"}`。

---

### Stage 1：双模型独立只读出方案（Gemini 默认模型 ∥ Codex `gpt-6.3-astra` + `ultra`）
先快速定位项目核心目录、依赖文件及 `GEMINI.md` / `AGENTS.md` / `CLAUDE.md`（若存在），随后**同时并行**启动两条完全独立的只读规划线（**盲审隔离原则**：双方基于同一份原始需求与上下文独立调研源码，互相不可见对方草稿，杜绝先入为主的锚定偏见）：

1. **方案 A · Gemini 默认模型线（Swarm 只读规划）**：
   - 参照 [prompt-templates.md](./references/prompt-templates.md)「模板 1A」派发 Swarm 规划 worker（使用默认 `workspace:"inherit"`，**调用 `swarm{action:"add"}` 时不传 `model` 参数，严格继承当前主会话 Gemini 默认模型**，严禁修改任何仓库文件）：
     - **一般需求（`STANDARD`）**：派发 1 名 `gemini-planner`，产出写入 `$RUN_DIR/01_gemini_plan.md`；
     - **复杂需求（`COMPLEX`）**：并行派发 `gemini-planner` + `risk-auditor`（均不传 `model`，完整继承当前 Gemini 默认模型），分别产出 `$RUN_DIR/01_gemini_plan.md` 与 `$RUN_DIR/01_risk_audit.md`。
2. **方案 B · Codex `gpt-6.3-astra (ultra)` 线（Rex 同 Tab 只读可见分屏）**：
   - 参照 [prompt-templates.md](./references/prompt-templates.md)「模板 1B」将同一份需求与上下文写入 `$RUN_DIR/01_codex_plan_prompt.md`；
   - 按第二章「2.1 Stage 1 专属：双方案只读可见分屏」启动分屏：
     - 当 `ACTIVE_ENGINE == codex`：在当前 Tab 内通过 `rex split --keep-open --label codex-plan` 启动只读 `codex exec -s read-only --ephemeral -m gpt-6.3-astra -c 'model_reasoning_effort="ultra"' -o "$RUN_DIR/01_codex_plan.md"`；
     - 当 `ACTIVE_ENGINE == claude`（已前置降级）或 `codex-plan` 运行期间触发额度/限流/鉴权/服务异常时：立即按 2.4 节协议在当前 Tab 内切换为只读分屏 `claude-plan`（`claude -p --permission-mode plan`，沿用用户默认模型，输出至 `$RUN_DIR/01_claude_plan.md`），并第一时间向用户播报降级原因；
     - 若处于非 Rex 环境且经用户显式授权兜底：调用 `codex_bridge.sh plan --cwd "$PROJECT_DIR" --prompt-file "$RUN_DIR/01_codex_plan_prompt.md" --out "$RUN_DIR/01_codex_plan.md"`（默认已锁定 `gpt-6.3-astra` + `ultra` 与只读模式，失败自动降级 Claude）。
   - 启动后立即向用户播报双方案并行进度（Gemini 默认模型规划线 + Rex 可见分屏 `codex-plan` [`gpt-6.3-astra` / `ultra`]）。
3. **汇聚双稿**：等待 Gemini 规划线回报且 `rex wait "$pane_plan"` 退出成功，核实两份独立方案文件均完整落盘后再进入 Stage 2。

---

### Stage 2：Gemini 深度融合双方案 → ⏸ Gate 1 用户亲自确认拍板
1. **双方案客观深度对比与融合（主控 Gemini 默认模型执行）**：
   - 完整通读 `$RUN_DIR/01_gemini_plan.md`（及复杂模式下的 `$RUN_DIR/01_risk_audit.md`）与 `$RUN_DIR/01_codex_plan.md`（若降级则为 `$RUN_DIR/01_claude_plan.md`）；
   - 保持客观中立（严禁偏袒任一方或机械拼接），逐项识别：
     - **核心共识**：两模型共同确认的架构边界、数据流与风险点；
     - **关键分歧与优势互补**：针对架构选型、契约签名、深层并发/边界防控、文件拆分与 Worktree 策略列出明确对比表，标清每项采纳 Gemini、采纳 Codex 还是综合改良，并给出工程依据；
     - **待用户拍板的可选决策点（如有）**：若存在架构路线、成本/扩展性权衡等不宜单方面替用户决定的重大分歧，显式列出选项与推荐方案留待用户定夺。
2. **输出融合定稿**：参照 [prompt-templates.md](./references/prompt-templates.md)「模板 2」将融合版 **《最终技术方案》** 落盘至 `$RUN_DIR/02_final_plan.md`，包含：
   - 双方案核心对比与融合决策表；
   - 核心设计决策与风险防控项；
   - **选定的后端编码执行器与降级策略**（标明主力 `codex` 默认配置或已前置降级 `claude` 默认模型及原因）；
   - **锁死的共享契约**（API 路径、入参/出参类型、错误码、核心 Schema）；
   - **并行分工与互斥白名单表**（明确前端独占路径、各执行器命名分屏独占路径、共享文件锁定策略、是否启用 Git Worktree）；
   - 确定性验收命令（构建、类型检查、Lint、单元测试）。
3. **⏸ Gate 1 强制暂停，由用户亲自确认**：
   - 在终端清晰呈现：双方案核心对比与取舍摘要、融合版《最终技术方案》关键内容、待用户决策项（如有），以及 **三份方案的可点击链接**（`01_gemini_plan.md`、`01_codex_plan.md`/`01_claude_plan.md`、`02_final_plan.md`），方便用户随时抽查原始细节；
   - **必须等待用户明确确认拍板**（若用户提出修改意见或选择了某个分歧选项，原地修订 `$RUN_DIR/02_final_plan.md` 并再次确认），未经用户同意严禁进入 Stage 3 / Stage 4。
4. **资源回收与前置准备**：用户拍板确认后立即 `swarm{action:"kill"}` 回收 Stage 1 规划 worker；若有共享契约文件或需要建 Worktree，在此先完成落盘/建树。

---

### Stage 3：前端高审美 UI 原型先行 → ⏸ Gate 2 人工确认（仅 `HAS_FRONTEND = true`）
> 若 `HAS_FRONTEND = false`，直接跳过进入 Stage 4。

1. 拉起 Swarm `frontend`（默认继承主会话模型，或按需指定 `gemini-4-neon-high`），参照「模板 3A-UI」基于 `$RUN_DIR/02_final_plan.md` 完成真实页面/组件、样式、交互态与静态 Mock，预留对齐契约的 Service / Hook 抽象并自检构建通过。
2. **⏸ Gate 2 暂停确认**：向用户列出前端文件、视觉要点与预览方式，等待确认；若需微调直接 `post_message` 给 `@frontend` 原会话修改。确认期间保持 `frontend` 为 `waiting`，不要 kill。

---

### Stage 4：分层并行开发（前端联调 ∥ 1~N 个可见执行器分屏）
1. **后端/模块可见分屏线（按 `ACTIVE_ENGINE` 启动 `codex` 或 `claude`）**：
   - 参照「模板 3B」为每个分片写入 `$RUN_DIR/<label>_prompt.md`（写清分屏名、独占白名单、禁止触碰区域、验收命令与结项汇报/落盘格式）；
   - 按第二章「2.2 编码方式 A（默认）」或「2.3 编码方式 B（可选）」在当前项目 Rex Tab 中打开带名字的可见分屏并下发任务（若 Stage 1 的只读规划屏已退出且当前 Tab 分屏较挤，可确认方案已落盘后关闭旧规划屏再开编码分屏）；
   - 立即向用户播报已开启的分屏名称、实际执行器（Codex 默认配置 / Claude Code 默认模型）、负责目录（及 Worktree 路径，如有），方便用户实时观看。
2. **前端联调线（仅 `HAS_FRONTEND = true`）**：
   - 通过 `post_message` 唤醒 `@frontend` 原会话执行「模板 3A-联调」，保持视觉零漂移接入真实接口并自检通过。
3. **协同监控、异常自动降级与汇总**：
   - 方式 A 通过适度间隔的 `rex capture` + `$RUN_DIR/<label>_result.md` 监控各分屏状态，遇审批/信任提示立即通知用户；
   - **一旦检测到某 Codex 分屏额度耗尽、限流或异常崩溃，立即按 2.4 节安全降级切换至 Claude Code 接管**（账号级错误联动切换其余未完成分片），全程对用户可见并即时播报；
   - 若使用了独立 Worktree，待所有并行分屏自测通过后，由主控按既定顺序合入主工作分支并核验无合并冲突，随后进入 Stage 5。

---

### Stage 5：Swarm 独立 `verifier` 审查与双线自动返工闭环（各自上限 ≤ 3 轮）
初始化 `fe_fix_round = 0`、`worker_fix_round = 0`、`MAX_FIX_ROUNDS = 3`。

1. 拉起独立审查员 `verifier`（默认继承主会话模型，或按需指定 `gemini-4-neon-high`），参照「模板 4A」只读执行五项硬核审查：全量 `git diff` 审计、契约与文件白名单核对（严查越界修改）、前端视觉零漂移检查、实跑全部确定性验收命令，并按 `[FRONTEND]` 与 `[WORKER:<label>]`（如 `[CODEX:codex-api]` / `[CLAUDE:claude-api]`）分级输出 P0/P1/P2 问题。
2. **主控仲裁与自动返工**：
   - **全绿通过（前后端与所有分片 P0 = 0 且 P1 = 0 且命令全绿）**：跳出循环进入 Stage 6。
   - **存在前端 P0/P1 且 `fe_fix_round < 3`**：`fe_fix_round += 1`，通过 `post_message` 打回 `@frontend` 修复。
   - **存在后端/模块分片 P0/P1 且 `worker_fix_round < 3`**：`worker_fix_round += 1`，参照「模板 4B」按分片写入 `$RUN_DIR/05_review_r${worker_fix_round}_${label}.md`：
     - 方式 A（默认）：通过 `rex send` + `rex send-key enter` 直接发回对应的原可见分屏修复，并监控完成状态；
     - **返工期故障降级**：若原 Codex 分屏在返工时触发额度耗尽或故障，立即按 2.4 节停掉原屏并新开 `claude-<模块名>` 可见分屏（提供 `02_final_plan.md` 与 `05_review_rN_<label>.md`）接力修复；
     - 方式 B（可选）：新开可见分屏执行 `codex exec resume` 或 `claude -p --resume`（带 `--keep-open`）修复并 `rex wait`。
   - 本轮打回项完成后通知 `@verifier` 复审，直至通过或触发 3 轮熔断（或连续 2 轮同一问题零进展时停止循环并输出《熔断汇报》）。

---

### Stage 6：收口与最终验收交付
1. **Swarm 收口**：在看板发布 `[done] 全部开发与审查验收完成`，并 `swarm{action:"kill"}` 回收剩余工作 worker（`frontend`、`verifier`）。
2. **可见分屏与 Worktree 收尾**：
   - 默认**保留已完成的可见分屏**（含降级前的故障 Codex 屏与接力的 Claude 屏），方便用户回看执行过程与最终输出；不擅自关闭，也不重命名 Rex Session。
   - 如使用了临时 Worktree，向用户汇报路径并确认是否执行 `git worktree remove` 清理（或在合并验证无误后按用户要求清理）。
3. 向用户输出精炼、高可读性的最终交付报告：
   - **双方案融合与执行链路摘要**（Gemini 默认模型 + Codex `gpt-6.3-astra (ultra)` 方案融合要点、各分屏实际执行器 Codex / Claude Code、是否发生自动降级及原因）；
   - **需求与方案达成度**；
   - **完整变更文件清单**（按 `frontend` 与各模块分片归类，附可点击链接）；
   - **Review 闭环记录**（各线轮次与拦截修复的关键 P0/P1 问题）；
   - **实测验证结果**（构建、类型检查、Lint、单测真实退出码）。
