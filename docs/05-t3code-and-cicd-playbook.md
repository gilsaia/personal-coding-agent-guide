# 05. T3 Code + GitHub/GHCR + 本地 Docker 正式部署落地手册

本手册串联整套个人 Agent 研发与部署闭环，按顺序执行即可在 1~2 小时内完成从零搭建：

1. **阶段 A**：在 Mac mini / Linux Hub 上部署 `T3 Code` + 手机 App 纯 Tailscale 扫码直连；
2. **阶段 B**：接入多台后端开发机（Remote SSH + 低权限账号 + Antigravity / Codex）；
3. **阶段 C**：配置 GitHub 安全防火墙（Fine-Grained PAT + `main` 分支保护 + 云端构建推 GHCR）；
4. **阶段 D**：本地 Linux 正式机拉取成品镜像滚动部署（含健康检查 + 失败自动回滚）。

---

## 阶段 A：Mac mini Hub 部署 T3 Code & 手机官方 App 直连

### 1. Mac mini 24×7 常驻防休眠设置
```bash
# 关闭系统睡眠与硬盘休眠，开启断电来电自动重启与网络唤醒
sudo pmset -a sleep 0 disksleep 0 autorestart 1 womp 1

# 可选：若需要彻底全局禁止休眠（注意：重启后仍生效且菜单栏“睡眠”会失效，恢复需执行 sudo pmset -a disablesleep 0）
# sudo pmset -a disablesleep 1
```
*(并在系统设置 → 软件更新中关闭“自动安装 macOS 更新”，避免夜间无预警重启。)*

> **重启自恢复提醒**：`t3 service install` 默认注册为用户级 `LaunchAgent`（`~/Library/LaunchAgents/`），若 Mac mini 断电重启停在登录界面或 FileVault 解锁界面，在人工登录桌面之前用户级服务不会自动拉起。请结合家庭物理安全环境权衡：保持手动登录（安全优先）或配置自动登录+自动锁屏（可用性优先）。

### 2. 安装 Tailscale 并开启 HTTPS Certificates
* **macOS 避坑**：做常驻 Hub 时**不要安装 Mac App Store 版 Tailscale**（受应用沙箱限制且默认无 CLI `PATH`，会导致 `tailscale serve` / `t3 up --tailscale` 异常）。推荐安装 **Homebrew 开源版**（`brew install tailscale && brew services start tailscale`）或 **官网 Standalone 独立安装包**（若用 Standalone App，需把 `/Applications/Tailscale.app/Contents/MacOS/Tailscale` 软链到 `PATH`）。
* 登录 [Tailscale Admin Console → DNS](https://login.tailscale.com/admin/dns)，开启 **MagicDNS** 和 **HTTPS Certificates**，确保你的 Mac mini 获得 `*.ts.net` 自动 TLS 证书。

### 3. 安装并常驻启动 T3 Code（纯 Tailscale 模式）
确保 Mac mini 已安装 Node.js 20+（如 `brew install node`）与 `git`，然后安装 `t3` CLI、禁用遥测并注册为常驻后台服务：

```bash
# 安装官方 T3 Code CLI（默认安装至 ~/.local/bin/t3，请确保 ~/.local/bin 在 PATH 中）
curl -fsSL https://t3.codes/install.sh | sh

# 将禁用遥测持久化写入 shell profile（注意：仅临时 export 对 launchd/systemd 后台服务不生效）
cat <<'EOF' >> ~/.zprofile
export T3CODE_TELEMETRY_ENABLED=false
export DO_NOT_TRACK=1
EOF
source ~/.zprofile

# 仅 Linux 宿主机需要授权非 root 用户操作 tailscale（macOS 依赖 admin 用户组，无需执行此行）
# sudo tailscale set --operator=$USER

# 注册为后台常驻服务（macOS 自动创建 launchd LaunchAgent，Linux 创建 systemd 用户服务）
t3 service install
t3 service start

# 通过 Tailscale Serve 暴露内网 HTTPS 并生成一次性配对二维码（也可前台调试用 t3 up --tailscale）
t3 pair --tailscale
```

> **关键避坑（防脑裂冲突）**：
> 1. **不要在 Mac mini Hub 上同时运行 `t3 service` 守护进程和 T3 Code Electron 桌面 App**，两者共用 `~/.t3` 与默认端口（`3773`）容易造成端口冲突或数据库锁争抢；Hub 机只跑 `t3 service`，日常操作全部从 Windows / 手机 / Web 接入。
> 2. 若想确保 `launchd` 服务进程本身也严格关闭遥测，可在 `~/Library/LaunchAgents/` 下生成的 T3 plist 的 `EnvironmentVariables` 中显式补充 `T3CODE_TELEMETRY_ENABLED=false` 与 `DO_NOT_TRACK=1` 后执行 `t3 service restart`。

### 4. 安全基线加固（装好后必做）
* **切换为人工审批模式**：在设置中将默认执行权限从 `Full Access` 切换为 **Supervised**，高危 Shell 命令与敏感修改必须经人工确认。
* **不登录 T3 Connect 云账号**：保持纯本地/Tailscale 模式，所有会话流量 100% 走你的私有内网。

### 5. 手机官方 App 与 Windows PC 接入
* **手机端**：在 App Store（iOS 18+）或 Google Play 下载官方 **T3 Code** App → 选择添加环境 → 直接扫描 `t3 up --tailscale` 生成的二维码（确保手机已开启 Tailscale，走前面建好的国内 DERP）。
  * *打开 App 即可使用完整监控大盘、实时流式反馈、审批与一键 PR；如需锁屏提醒，可额外在开发机或 GitHub Actions 里挂一个脱敏的 Bark / ntfy / 飞书 Webhook 当“门铃”。*
* **Windows 主力机**：安装 T3 Code Windows 桌面端（Electron）或用浏览器打开 Mac mini 的 `https://<macmini>.<tailnet>.ts.net` 地址，并在宿主机路由里同时保留 `LAN`（家里局域网满速）与 `Tailscale`（外网自动切换）。

---

## 阶段 B：挂接多台后端开发机 & 多 Harness（Antigravity / Codex）

### 1. 后端 Linux 开发机建立无 `sudo` 低权限用户
```bash
# 在后端开发机上创建专门跑 Agent 的低权限用户
sudo useradd -m -s /bin/bash agentdev
sudo passwd agentdev

# 仅授予指定工作目录权限，绝对不加入 sudo / docker 正式组
sudo mkdir -p /srv/agent-workspaces
sudo chown -R agentdev:agentdev /srv/agent-workspaces
```

### 2. 在后端开发机安装并登录所需 Harness
切换到 `agentdev` 用户，安装你日常使用的 CLI 工具并完成登录认证（注意将安装路径写入登录 shell 的 `PATH`，保证非交互 SSH 可直接调用）：
* **Google Antigravity**：运行 `curl -fsSL https://antigravity.google/cli/install.sh | bash` 安装独立 `agy` CLI（默认落 `~/.local/bin/agy`，桌面 App 不自带该 CLI）并登录，确认 `agy acp --help` 正常；
* **OpenAI Codex CLI**：安装 `codex` 并完成认证；
* **Claude Code / OpenCode**：按需安装。

### 3. 在 T3 Code 中通过 Remote SSH 挂接开发机
1. 在 Mac mini Hub 上**单独生成一把专用 SSH 密钥**（如 `~/.ssh/id_ed25519_agent_hub`，不要复用你的 GitHub 个人主私钥），配置免密登录 `agentdev@<linux-dev-tailscale-ip>`；
2. 打开 T3 Code：`Settings → Environments → Add environment → SSH`，填入 `agentdev@<linux-dev-tailscale-ip>`；
3. T3 Code 会自动在远端拉起轻量服务。**代码、Git 仓库、CLI 登录凭证全部留在后端开发机本地**，不跨机拷贝密钥；
4. 把本仓库 [`templates/agent-skill/dev-test-pr-sop.md`](../templates/agent-skill/dev-test-pr-sop.md) 放入各项目的 `AGENTS.md` / Skills 目录，统一约束 Antigravity 与 Codex 的开发、自测与汇报格式。

---

## 阶段 C：GitHub 安全防火墙配置

### 1. 为 Agent 签发最小权限 Fine-Grained PAT
进入 GitHub：`Settings → Developer settings → Personal access tokens → Fine-grained tokens → Generate new token`：
* **Repository access**：选择 `Only select repositories`，**只勾选你的个人项目仓库**；
* **Repository permissions**：
  * `Contents`：`Read and write`（用于推送 `agent/*` 分支）
  * `Pull requests`：`Read and write`（用于自动创建与更新 PR）
  * `Metadata`：`Read-only`
  * **`Workflows`：保持 `No access`（绝对严禁给写权限！）**
* 将该 Token 配置给开发机上的 `agentdev` 用户用于 `git push` 和 `gh pr create`。

### 2. 开启 `main` 分支保护（Ruleset）
在每个个人仓库的 `Settings → Rules → Rulesets` 新建规则，保护 `main` 分支：
* 勾选 **Restrict deletions**（禁止删分支）
* 勾选 **Block force pushes**（禁止强推）
* 勾选 **Require a pull request before merging**（禁止直接 push `main`，必须走 PR 由你本人手动点击 Merge）

### 3. 添加云端构建 + 本地部署流水线
将 [`templates/github-actions/build-and-deploy.yml`](../templates/github-actions/build-and-deploy.yml) 复制到个人项目的 `.github/workflows/build-and-deploy.yml`。

核心安全机制：
* **触发条件严格限定为 `push: branches: [main]`**（**绝不监听 `pull_request` 事件**）；
* `build` Job 运行在 **GitHub 官方云端一次性容器**中，完成编译并将镜像打上 `sha-<commit>` 和 `latest` 标签推到私有 `ghcr.io/<owner>/<repo>`；
* `deploy` Job 仅在 `build` 成功后运行，由本地正式机的 Self-Hosted Runner 拉取已构建成品镜像并执行固定脚本。

---

## 阶段 D：本地 Linux 正式机安全部署（零入站端口 + 自动回滚）

### 1. 正式机目录与凭证隔离
在本地正式 Docker 宿主机上为每个项目创建固定目录（正式 `.env` 永远只存在于这里，不进 Git、不放开发机）：

```bash
sudo mkdir -p /opt/prod-apps/my-app
cd /opt/prod-apps/my-app
```

放入：
* [`templates/docker-prod/docker-compose.yml`](../templates/docker-prod/docker-compose.yml)（注意根据业务镜像内实际存在的工具调整 `healthcheck` 命令，`slim`/`distroless` 镜像通常不自带 `wget`）
* [`templates/docker-prod/deploy.sh`](../templates/docker-prod/deploy.sh)（执行 `chmod +x deploy.sh`）
* 正式机专属 `.env`（`chmod 600 .env`，包含正式 DB 密码与业务密钥）

### 2. 登录私有 GHCR（使用只读 `read:packages` Token）
```bash
echo "<YOUR_GHCR_READ_ONLY_PAT>" | docker login ghcr.io -u <YOUR_GITHUB_USERNAME> --password-stdin
```

### 3. 安装仅监听私有仓库的 GitHub Actions Self-Hosted Runner
在 GitHub 个人仓库的 `Settings → Actions → Runners → New self-hosted runner` 按官方提示安装，并打上标签 `home-prod-docker`：
* 该 Runner **只走纯出站 HTTPS** 连 GitHub，家用路由器无需开放任何端口；
* **严禁将此 Runner 注册到任何 Public 仓库**（只允许绑定你本人独占的 Private 仓库）；
* 也可以将 Runner 替换为 **`Komodo v2.4.0+`**（只监听 Tailscale 内网、防火墙锁死 Periphery `8120` 端口、手动或定时从 GHCR 拉取镜像），可视化查看容器日志与一键回滚。

---

## 端到端日常使用流程（4 步闭环）

1. **下发任务**：在 Windows（或手机 T3 Code App）选定开发机与 Antigravity / Codex，发出需求；
2. **监控与审批**：手机打开 T3 Code App 看进度大盘，关键命令点审批；
3. **审查与合并**：Agent 完成编码与隔离测试后自动提 GitHub PR 并附结构化测试汇报 → 你在手机/电脑确认无误，点击 **Merge 到 `main`**；
4. **安全上线**：GitHub 云端构建镜像推私有 GHCR → 本地正式机自动拉取镜像执行 `deploy.sh` 滚动更新 → 通过 `/health` 探针校验后发上线通知（健康检查失败则自动回滚至上一个镜像版本）。
