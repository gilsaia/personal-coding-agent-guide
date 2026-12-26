# Personal Coding Agent Guide（个人多机编码 Agent 编排与安全落地指南）

一套面向个人开发者的 **「家用 Hub 中转 + 多台后端开发机 + PC/手机多端监控审批 + 多 Harness 兼容 + 本地 Docker 安全闭环部署」** 完整选型思考与实操落地指南。

> 本文档完整沉淀了从需求拆解、2026 主流开源多 Agent 编排器横向对比、全链路安全与移动端隐私审计，到最终落地 **「Tailscale（国内自建 DERP）+ T3 Code（官方 App 直连）+ GitHub/GHCR + 本地 Docker 正式环境安全发布」** 的架构演进与可直接复用的配置模板。

---

## 核心解决什么问题？

当你手头拥有以下典型个人研发硬件，希望打造一套**高安全可控、好维护、跨多端、不绑定单一 AI 厂商**的个人编码 Agent 平台时：

* **常驻家用服务器**：Mac mini / Linux 服务器作为 24×7 主力中转 Hub
* **多台后端开发机**：Linux / macOS / Windows 混合环境执行编码与测试
* **多端协同**：PC（Windows / macOS）主力操作与看反馈，手机端随时监控状态、查看汇报、点击审批
* **多 Harness 兼容**：同时驾驭 **Google Antigravity（`agy` / `agy acp`）**、**OpenAI Codex**、**Claude Code**、**OpenCode** 等主流编码 Agent
* **端到端闭环**：个人项目跑通 **需求下发 → 自动编码 → 隔离测试 → PR 验收 → 本地 Docker 正式环境安全上线与回滚**

---

## 最终推荐架构一览

```text
[Windows PC / 手机 T3 Code 官方 App]
        │
        │  Tailscale 内网加密直连（配国内自建私有 DERP，零第三方云中继）
        ▼
[Mac mini 主力中转 Hub: T3 Code (`t3 up --tailscale`, Supervised 模式)]
        │
        ├── Remote SSH ──▶ [后端开发机: Linux / Mac / Win（无 sudo 低权限用户）]
        │                    • 运行 Antigravity / Codex / Claude Code
        │                    • 1. Dev: 自动隔离 Git worktree 编码 + 单测
        │                    • 2. Test: 拉起独立测试容器验证，输出结构化反馈
        │                    • 3. Push: 仅用受限 Fine-Grained PAT 推分支 & 提 PR
        │                                       │
        │                                       ▼
        │                       [GitHub 私有仓库（安全防火墙）]
        │                       • main 分支保护：仅本人手动点 Merge
        │                       • Agent Token 严禁 workflows: write 权限
        │                       • 云端 Actions 自动构建镜像 → 推送私有 GHCR
        │                                       │
        │                                       ▼ （仅出站 HTTPS，家用路由器零开端口）
        │                       [本地 Linux 正式机（Docker 生产环境）]
        │                       • 仅拉取 GHCR 成品镜像 → 固定 compose 滚动更新
        │                       • 健康检查失败自动回滚上一版镜像
        │
        └──（可选）极简脱敏“门铃”通知（Bark / ntfy / 飞书）
             仅发脱敏状态提醒，收到响声直接打开 T3 Code App 处理
```

---

## 文档导航

### 思考与选型演进
1. [01. 需求拆解与 4 种产品形态演进思考](docs/01-requirements-and-paradigms.md)
   * 为什么不要试图用一个单体工具包揽一切？
   * “超级生活管家 / 专职编码驾驶舱 / 终端多机底座 / 异步看板流水线” 4 种范式的真实体感与再开发陷阱
   * 硬件如何物理分工（Mac mini Hub vs Linux 正式机）
2. [02. 主流开源编码 Agent 编排器横向对比](docs/02-orchestrator-comparison.md)
   * `T3 Code`、`Happier`、`Paseo`、`Herdr`、`Persona`、`Paperclip` 等核心方案全维度对比
   * 重点拆解 `T3 Code` 的 6 大优势与 4 个真实局限
3. [03. 全链路安全审计与手机端隐私真相](docs/03-security-audit-and-mobile.md)
   * 为什么“开源 ≠ 默认安全”？（含真实 CVE 与中继审计复盘）
   * 手机原生 App 后台推送（APNs / FCM / Expo / T3 Connect）的真实隐私边界
   * 飞书长连接方案 vs 专属 App 直连的真实体验对比与取舍
   * 守住正式 Docker 环境的 5 条安全铁律

### 实操落地手册
4. [04. 国内环境 Tailscale 外网加速指南（自建私有 DERP）](docs/04-tailscale-derp-guide.md)
   * 官方控制面 + 国内 VPS 自建 DERP vs Headscale vs EasyTier 对比
   * 防白嫖鉴权（`DERP_VERIFY_CLIENTS=true`）、无备案高位端口 + 自签证书 `CertName` 配置全流程
5. [05. T3 Code + GitHub/GHCR + 本地 Docker 正式部署落地手册](docs/05-t3code-and-cicd-playbook.md)
   * Mac mini 启动 `t3 up --tailscale` + 手机 App 零云账号扫码直连
   * `Supervised` 审批模式加固、Remote SSH 挂接多台开发机、Antigravity / Codex 接入
   * GitHub Fine-Grained PAT + `main` Ruleset + 云端构建 GHCR + 本地正式机健康检查与自动回滚

### 可直接复用的配置模板
* `templates/derp/docker-compose.yml` — 国内 VPS 自建 Tailscale DERP 中继容器配置
* `templates/tailscale/acl-derpmap.jsonc` — Tailscale 管理后台 ACL `derpMap` 模板
* `templates/github-actions/build-and-deploy.yml` — 安全版 GitHub Actions（云端构建推 GHCR + 本地正式机仅拉成品镜像部署）
* `templates/docker-prod/docker-compose.yml` & `templates/docker-prod/deploy.sh` — 本地正式机固定 Compose 模板与带健康检查/自动回滚的安全部署脚本
* `templates/agent-skill/dev-test-pr-sop.md` — 跨 Harness（Antigravity / Codex / Claude Code）通用的「开发 → 隔离测试 → 结构化汇报提 PR」标准 SOP

---

## 核心安全红线（TL;DR）

1. **绝不把正式环境的 `/var/run/docker.sock` 或生产机 SSH 私钥交给 AI Agent**——开发机和正式机必须物理或虚拟机硬隔离。
2. **用受保护的 Git `main` 分支当 AI 与正式环境之间的唯一防火墙**——Agent 只能推特性分支和提 PR，且 Fine-Grained PAT **严禁授予 `workflows: write` 权限**。
3. **构建与正式运行分离**——在 GitHub 云端构建成品镜像推私有 GHCR，本地正式机只做 `docker compose pull && up -d`，绝不在正式机上跑未经审计的编译脚本。
4. **全链路零公网入站端口**——手机与 PC 走 Tailscale（配自建国内 DERP）直连，正式机部署用纯出站 HTTPS 拉取。

---

## License

[MIT](LICENSE)
