# 抖音小站互动内容：从创作到发布全流程指南

> 适用范围：抖音移动端互动内容（Canvas 2D / Three.js / LayaAir / Cocos / Godot），基于官方**抖音小站CLI（`douyin-interact-bridge-cli`）**整理。

---

## 一、 申请资格、安装与登录授权（首次准备）

### 1. 申请创作资格 / 邀请码
- **官方申请入口**：[抖音小站邀请码申请问卷](https://wj.toutiao.com/q/v2/7714997696545046591/tq44Q4V1/414b/#/)
- 提交后由抖音官方运营审核、分批开通。
- 后续如果切换新抖音账号创作，或登录授权时页面提示需要邀请码 / 返回 `40380`，均通过此问卷申请。

### 2. 安装与升级抖音小站CLI
- **官方安装指南**：https://creator.douyin.com/doubridge/interact_bridge_cli/install.md
- 安装命令（会自动联动安装或升级 CLI 和 `douyin-interact-bridge-skill`）：

```bash
# macOS / Linux
curl -fsSL https://creator.douyin.com/doubridge/interact_bridge_cli/install.sh | bash
```

```powershell
# Windows PowerShell
irm https://creator.douyin.com/doubridge/interact_bridge_cli/install.ps1 | iex
```

- 常用维护命令：
  - 查看当前版本：`douyin-interact-bridge-cli version --json`
  - 手动升级 CLI 与 Skill：`douyin-interact-bridge-cli upgrade`（平时启动 CLI 也会自动检测更新）

### 3. 浏览器授权登录 & 核验资格

```bash
# 发起浏览器扫码/确认授权（授权链接 10 分钟内有效）
douyin-interact-bridge-cli login --json

# 等待并确认授权完成
douyin-interact-bridge-cli auth wait --json

# 核验登录与创作资格（access_granted 为 true 即已开通）
douyin-interact-bridge-cli auth status --require-access --json
```

- 登录凭证保存在本机 `~/.douyin-interact-bridge-cli/session.json`，连续 **30 天**未使用才会过期；过期或失效时重新执行 `login --json` 即可。

---

## 二、 从制作到正式发布的完整 6 步流程

### 第 1 步：建工程与双场景开发
生成带 `dy` SDK、安全区与云存档封装的参考模板：

```bash
douyin-interact-bridge-cli template <空目录> --engine canvas --name <互动内容名> --json
# 引擎可选：canvas（默认）| threejs | laya | cocos
```

**开发硬约束（避坑必看）**：
- **双场景必须拆分**：
  - **Feed 沉浸流**（如 `scenes/feed.js`）：仅允许独立单击，禁止双击、拖动、滑动、长按、业务弹窗和自绘「进入详情」按钮。
  - **详情页**（如 `scenes/detail.js`）：承载完整玩法，可使用拖动、滑动、多回合策略等丰富交互。
- **全本地资源与格式规范**：
  - 不依赖外链 CDN、不跳外链、禁止自由文本输入（不可用输入框或自绘键盘）。
  - **禁用 `.webp`**（平台编译会静默剔除，改用 `.png` / `.jpg`）。
  - **禁用 `.ogg`**（iOS 无法解码）及 **运行态 Web Audio 合成音频**（音效统一离线转为 `44.1 kHz MP3`）。
  - **禁用 `.woff2`**（中文字体统一用 `.ttf` 子集，避免中文显示方框）。
  - Canvas 2D **禁用 `ctx.clip()`**，全部按钮与界面画在画布内，可点击热区不小于 `88×88` 并避开安全区与宿主按钮。
  - 最终互动内容包 ZIP 严格 `< 50 MiB`。

### 第 2 步：静态校验、打包与本地模拟器预览

```bash
# 1. 静态转换与规则校验（必须 errors: []）
douyin-interact-bridge-cli check <工程目录> --json

# 2. 打出候选互动内容包 ZIP（注意：ZIP 必须输出到工程目录外面）
douyin-interact-bridge-cli pack <工程目录> --out <工程外路径/xxx.zip> --json

# 3. 启动本地电脑模拟器预览
douyin-interact-bridge-cli preview <工程目录或ZIP> --scene feed
```

- 正式上传前需通过完整双 DPR 无头自检（Feed → 详情 → Feed 往返 + 独立详情冷启动）。
- **注意**：模拟器和抖音真机的能力尚未完全对齐，模拟器预览结果仅供参考，实际效果以真机为准。

### 第 3 步：准备标题和封面，上传平台草稿
- **标题**：1～30 个字，禁止使用「测试」「我的互动内容」等占位名。
- **封面**：竖版 PNG 或 JPG，`≤ 10 MB`，主体放在画面中间（发布页会裁切成约 3:4 竖图），**封面文件必须放在工程目录外面**，防止被打进 Feed 主包拖慢首屏加载。

```bash
# 首次上传（自动建任务并记录 task_id / app_id 到 <工程>/.douyin-interact-bridge-cli/state.json）
douyin-interact-bridge-cli upload <工程目录> --title "作品标题" --cover "/绝对路径/封面.png" --json

# 后续修改迭代（不改标题封面时可省略 --title 和 --cover，版本号自动递增）
douyin-interact-bridge-cli upload <工程目录> --json
```

- **草稿机制**：投稿前可以**反复修改并重新 `upload`**（版本号 `0.0.1` → `0.0.2` …）；未投稿的草稿仅本人可见，其他用户刷不到。
- 如果等待平台处理超时，**不要盲目重复上传**，改用 `status --json` 查询处理结果。

### 第 4 步：手机真机预览 / 真机调试（投稿前强烈建议）

```bash
# 生成手机真机扫码预览二维码（有效期 24 小时，仅供本人预览）
douyin-interact-bridge-cli real-device-preview <task_id> --mode preview --json
```

**手机扫码前置要求**：
- 手机端 **抖音 APP 版本 ≥ 41.1.5**；
- 手机端登录的抖音账号必须与 **本机 CLI 授权的抖音账号一致**；
- 二维码 **仅供本人预览**，过期后重新运行命令生成即可；
- 若需连接手机实时抓取真机日志排障，可使用真机调试模式：
  `douyin-interact-bridge-cli real-device-preview <task_id> --mode debug --platform android|ios`（iOS 需系统 17.4 及以上）。

### 第 5 步：正式投稿发布
确认真机玩法、手感、音效、标题、封面及话题标签（如 `#抖音小站`）无误后执行：

```bash
douyin-interact-bridge-cli publish <工程目录> --json
```

- CLI 会自动在浏览器打开**抖音小站发布页**，由你在网页里核对标题与封面、添加话题并点击**确认投稿**。
- **重要红线**：
  - **每个互动内容任务只能投稿一次**，投稿后进入平台审核，**不能再覆盖更新原任务的包**。
  - 投稿后若想改版重发，必须使用 `upload --new` 新建一个独立作品任务重新上传与投稿：
    ```bash
    douyin-interact-bridge-cli upload <工程目录> --new --title "新标题" --cover "/绝对路径/封面.png" --json
    ```

### 第 6 步：投稿后查进度与审核结果
在网页完成投稿后，运行状态查询确认已提交：

```bash
douyin-interact-bridge-cli status <工程目录> --json
```

---

## 三、 官方网页入口与状态查询速查表

| 场景 / 需求 | 入口或命令 | 注意事项 |
|---|---|---|
| **申请创作资格 / 邀请码** | [邀请码申请问卷](https://wj.toutiao.com/q/v2/7714997696545046591/tq44Q4V1/414b/#/) | 提交后等待运营开通 |
| **查看未投稿草稿** | 使用作品直达链接，或执行 `douyin-interact-bridge-cli open <工程目录> --json` | ⚠️ **作品管理列表只展示已发布作品**，未投稿草稿不会出现在列表中，必须通过直达链接查看 |
| **管理已发布作品** | [抖音小站作品管理](https://creator.douyin.com/doubridge/works) | 查看已投稿发布的互动内容 |
| **查看审核进度 / 驳回原因** | [抖音创作者中心](https://creator.douyin.com) → **「内容管理」** | 查看审核是否通过、未通过原因及线上状态 |
| **CLI 查单个作品处理/投稿状态** | `douyin-interact-bridge-cli status <工程目录> --json`（或加 `--task <task_id>`） | 查看 `stage_text`（待上传/处理中/处理成功/处理失败）、`fail_reason` 与 `publish_status_text`（未投稿/待提交/已投稿） |
| **CLI 查名下全部云端作品** | `douyin-interact-bridge-cli list --json` | 列出最近上传的任务名称、任务 ID、处理进度与投稿状态 |
| **导出日志找平台排查故障** | `douyin-interact-bridge-cli log export --json` | 打包 `~/.douyin-interact-bridge-cli/logs/` 中带 `logid` 的脱敏日志 ZIP，直接转发给平台运营/研发排查 |
