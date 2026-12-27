# 02. 主流开源编码 Agent 编排器横向对比

在明确“多机 + Windows 主操作 + 手机监控反馈 + 多 Harness（Antigravity/Codex）+ 高安全可控”的前提下，对 2026 年主流开源编码编排器做了系统性横向对比。

---

## 一、核心候选总览对比表

| 维度 | **T3 Code** (`pingdotgg/t3code`) | **Happier** (`happier-dev/happier`) | **Paseo** (`getpaseo/paseo`) | **Herdr** (`herdrdev/herdr`) | **Persona** (`nwverse/persona`) | **Paperclip** (`paperclipai/paperclip`) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **产品定位** | 专职多 Agent 控制面 | E2EE 跨端遥控 + 自建中继 Hub | 插件化多机编码工作台 | Rust 终端多路复用底座 | 生活+开发大一统 SuperAgent | 虚拟团队/组织治理编排 |
| **开源协议** | MIT（商标归原团队） | **MIT（全套含中继）** | Apache-2.0（部分组件留意协议） | **Apache-2.0** | MIT | MIT |
| **社区体量与置信度** | **9万+ Star**，审计多，极高 | ~2.8k Star，成长期 | 偏新锐，增长快 | **5.6万+ Star**，官方签名+依赖审计 | 偏早期（百~千级） | 社区活跃 |
| **多后端开发机** | 原生 **Remote SSH** 多环境，凭证留原地 | **中心 Relay Hub + 各机 Daemon** | 各机 Daemon + 多端直连/中继 | 原生 `herdr machine add` SSH 聚合 | Hub + Persona Link 节点 | 适配器挂接 |
| **Windows 端体验** | Electron 桌面 + Web（成熟） | 原生桌面 + Web（成熟） | Electron 桌面 + Web | 终端/桌面（偏极客） | Electron 壳 + 托盘 Link + Web | Web 看板 |
| **手机端监控体验** | **官方 iOS/Android App** + Web | **官方 iOS/Android App** + Web | 官方 iOS/Android App + Web | 无原生图形 App（需 SSH 或自配推送） | 多端原生壳 + 飞书模块 | 移动端 Web |
| **Antigravity / Codex** | **原生支持 + ACP**，支持同线程切换 | 支持 Antigravity / Codex / Claude | 原生 Codex + ACP/Antigravity | 通用 CLI，零侵入兼容 | `agybridge` + Codex + Herdr 桥接 | 支持主流 CLI Harness |
| **传输安全与中继** | 支持纯 Tailscale/LAN 直连；**云中继非默认 E2EE** | **默认客户端 TweetNaCl E2EE** + 一键自建中继 | 本地直连；远程中继为 E2EE WebSocket | 纯 OpenSSH，零云中继 | 本地 Hub + bwrap 沙箱 | 自托管 Web + Postgres |
| **再开发 / 自定义难度** | **低**（纯 TS：React+Vite+Node，前后端解耦） | 中低（TS + Expo + 自建中继） | **极佳插件化**（`@getpaseo/plugin` 双端插件） | 底层强、自画 UI 成本高 | 扩展友好，原生多端改造成本高 | Web 流程与看板易二开 |

---

## 二、为什么最终选定 `T3 Code` 作为家里主力？

在配合 **「Tailscale + 国内自建 DERP 加速」** 抹平外网直连速度后，`T3 Code` 的综合均衡度脱颖而出。

### T3 Code 的 6 大核心优势

1. **社区体量与适配迭代速度断层领先**
   * MIT 开源、9 万+ Star，经过大量社区静态安全审计。
   * 底层 CLI Harness（Antigravity / Codex / Claude Code）更新极快，大社区意味着协议变动和兼容性 Bug 修复最快，长期当主力省心。
2. **Git Worktree 彻底后台隐形化，专注看反馈与一键 PR**
   * 每个任务线程在后台自动分配隔离的 Git worktree，避免并发改坏工作区；
   * 前台不需要手工折腾分支和 worktree，只需要看每轮结构化汇报和按轮次整理的 Diff，确认后**一键 Commit → Push → 创建 GitHub PR**，无缝对接下游 CI/CD。
3. **同一线程中途无缝切换 Harness**
   * 作为纯 BYOS（自带订阅）控制面，原生支持 **Antigravity、Codex、Claude Code、OpenCode 及所有 ACP Agent**；
   * 可以在同一个任务线程里先用 Codex 写核心架构，中途直接切 Antigravity 或 Claude Code 补测试、做审查，上下文平滑衔接。
4. **原生 `Remote SSH` 多后端机 + 多路由无缝切换**
   * 只需在设置里配置后端 Linux/Mac 开发机的 SSH 地址，自动拉起远端轻量服务，**代码、Git 仓库和 Agent 登录态全部留在各自开发机原地**，绝不集中抽走凭证；
   * 同一台宿主机支持同时配 `LAN + Tailscale + SSH` 多路由，在家自动走局域网满速，出门自动切 Tailscale，不中断后台任务。
5. **纯编码视角 + 前后端严格边界**
   * Server 独占进程、终端、Git 与持久化状态；Windows 桌面端、Web 和手机 App 都是薄控制面，刷新、重启或换设备不会打断后台干活的 Agent。
6. **Web / Windows 桌面端轻定制阻力极低（移动端相对高）**
   * 干净的 TypeScript Monorepo，各端自定义难度差异明显：
     * **`apps/web`（React + Vite + TS）**：**极低**，所有核心界面（看板、Diff、审批卡片、快捷操作）都在这里；
     * **`apps/desktop`（Electron + TS，含 Windows 端）**：**改 UI 极低 / 改原生壳中等**——官方桌面端内置 **View → Use Custom Frontend...**（Windows 按 `Alt` 调出菜单），可直接指向你改过的本地 Vite 服务或编译好的 `dist` 目录，**完全不必重新打包签名 Windows `.exe` 安装包，也不用动后端 `apps/server`**；仅需魔改系统托盘/全局快捷键/内置预览浏览器主进程时才需重编 Electron；
     * **`apps/server`（Node.js + TS）**：**中等（尽量少动）**，通过 `packages/contracts` 与前端解耦，日常研发流定制尽量放在 Skills / `AGENTS.md` / MCP；
     * **`apps/mobile`（React Native / Expo）**：**高**，与 `apps/web` 不共享 DOM，改源码后 iOS 需开发者账号/重签发布；务实做法是手机日常审批用官方 App，自定义界面走手机浏览器/PWA 访问。

### 必须提前知道的 4 个局限与避坑点

1. **安全默认值偏松**：首次安装后必须切为 **Supervised（人工审批模式）**，并在后端开发机上使用无 `sudo` 的低权限系统用户。
2. **后台原生推送强依赖 T3 Connect**：如果不登录官方 T3 Connect，纯 Tailscale 直连下 App 打开时功能 100% 完整，但切后台/锁屏时不会弹出 APNs/FCM 推送。可通过极简脱敏“门铃”（Bark / ntfy / 飞书 Webhook）优雅补齐。
3. **Antigravity 极少数原生专属特性的协议差**：通过标准 ACP（`agy acp`）接入时，常规编码、工具调用与审批都很顺滑，但官方客户端里个别高度专属的原生斜杠命令可能无法 100% 还原，遇到这类极少数场景切回原生 `agy` 即可。
4. **不直接支持本地 Ollama 大模型**：官方明确定位为“封装外部编码 Agent CLI”，不直接做本地 LLM 推理。

---

## 三、其余主力备选什么时候该选？

* **选 `Happier`**：如果你极度看重 **“即使在自建中继上也强制默认端到端加密（TweetNaCl E2EE）”**，且想要一个体量适中、更容易直接往主仓提交 PR 的开源阵地。
* **选 `Paseo`**：如果你计划通过**写双端插件（`@getpaseo/plugin`）**长期叠加大量自定义前端卡片/渲染器，且不想维护 Fork。
* **选 `Herdr`**：如果你是纯终端极客、追求最低攻击面（Rust + 官方签名 + 纯 SSH）、且不强求图形化手机 App。
* **选 `Paperclip`**：如果你的核心诉求偏向“多角色异步看板 + 预算上限治理”，而非高频实时交互。
