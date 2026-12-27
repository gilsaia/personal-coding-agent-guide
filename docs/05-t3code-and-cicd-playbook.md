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
* **macOS 避坑**：做无显示器（Headless）常驻主机时**不要安装 Mac App Store 版 Tailscale**（受应用沙箱限制且默认无 CLI `PATH`，会导致 `tailscale serve` / `t3 pair --tailscale` 异常）。推荐安装 **Homebrew 开源版**：
  ```bash
  brew install tailscale
  # 以系统级 LaunchDaemon 启动（断电重启后无需登录桌面即可自动连网）
  sudo brew services start tailscale
  sudo tailscale up
  # 开源 tailscaled 以 root 运行，授权当前用户免 sudo 操作 tailscale serve
  sudo tailscale set --operator=$USER
  ```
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

# 注册为后台常驻服务（macOS 自动创建 launchd LaunchAgent，Linux 创建 systemd 用户服务）
t3 service install
t3 service start

# 通过 Tailscale Serve 暴露内网 HTTPS 并生成一次性配对二维码（也可前台调试用 t3 up --tailscale）
t3 pair --tailscale
```

> **重要权限与避坑提示**：
> 1. **T3 Code 的进程权限真相**：`t3 service` 及其拉起的 Agent 会完整继承当前操作系统用户的读写权限（macOS TCC 弹窗只拦桌面/文稿/下载等目录，**不拦** `~/.ssh`、`~/.aws` 等隐藏配置目录）。因此若将 Mac mini 作为**受控运维助手台**（协助管理生产 Docker），应做到：**不在这里跑陌生第三方代码仓库 + 锁死 `Supervised` 模式 + 清理闲置云端 AK + 不存无密码生产机 root 私钥（改用 Komodo 受限 API 与 Tailscale SSH `check` 模式）**；若不想让 Agent 接触个人主目录，则另建无管理员权限的独立账号或只把 T3 装在隔离的 Linux 开发机 VM 上。
> 2. **防脑裂冲突**：**不要在 Mac mini 上同时运行 `t3 service` 守护进程和 T3 Code Electron 桌面 App**，两者共用 `~/.t3` 与默认端口（`3773`）容易造成端口冲突或数据库锁争抢；日常操作直接从 Windows / 手机 / Web 接入。
> 3. 若想确保 `launchd` 服务进程本身也严格关闭遥测，可在 `~/Library/LaunchAgents/` 下生成的 T3 plist 的 `EnvironmentVariables` 中显式补充 `T3CODE_TELEMETRY_ENABLED=false` 与 `DO_NOT_TRACK=1` 后执行 `t3 service restart`。

### 4. 安全基线加固（装好后必做）
* **切换为人工审批模式**：进入 **Settings → Project Defaults → Default permissions**，将默认的 `Full access` 切换为 **`Supervised`**（对应 `settings.json` 中的 `"defaultRuntimeMode": "approval-required"`）。
* **不登录 T3 Connect 云账号**：保持纯本地/Tailscale 模式，所有会话流量 100% 走你的私有内网。
* **本地 + 外网双路由（LAN + Tailscale 自动切换）**：
  * 如果希望在家不用开手机/PC 的 Tailscale 也能直连，可执行 `t3 up --lan --no-connect` 同时开放私有局域网监听（`privateNetworkOnly: true`，仅靠 Pairing Code 认证），并保留 `tailscale serve` 的 `https://*.ts.net` 作为外网备用路由；
  * **注意**：每次执行 `t3 up` 重写系统服务文件后，检查并确保 `T3CODE_TELEMETRY_ENABLED=false` 与 `DO_NOT_TRACK=1` 仍保留在服务环境变量中（Linux 建议用 systemd drop-in `t3code.service.d/10-overrides.conf` 持久化，升级或重跑 `t3 up` 也不会丢失）。

### 5. 手机官方 App 与 Windows PC 多环境合并接入
* **手机端**：在 App Store（iOS 18+）或 Google Play 下载官方 **T3 Code** App → 进入 **Settings → Connections → Add environment** 逐台配对你的环境（关闭 T3 Connect 时，各客户端本地独立保存环境列表，不会自动云同步）。
  * 在每个环境的 **Routes → Add route** 中同时加入 **LAN 地址（排第一顺位，在家优先直连）** 和 **Tailscale HTTPS 地址（排第二顺位，出门开 Tailscale 自动走国内私有 DERP）**。
  * *如需锁屏主动提醒，可额外在开发机或 GitHub Actions 里挂一个脱敏的 Bark / ntfy / 飞书 Webhook 当“门铃”。*
* **浏览器 / Windows 主力机**：
  * 不要为不同机器开多个独立标签页，而是只打开一个主页面，在 **Settings → Connections → Add environment** 里把所有环境合并到同一界面侧边栏（注意：若当前页面为 `https://`，Chrome Mixed Content 策略要求添加的远程地址也为 `https://*.ts.net`）。
  * Windows 桌面端若需自定义前端界面，按 `Alt` → **View → Use Custom Frontend...** 直接挂载修改后的 `apps/web` 本地 Vite 服务或 `dist` 目录即可。

---

## 阶段 B：挂接多台后端开发机 & 多 Harness（Antigravity / Codex）

### 1. 后端 Linux 开发机建立无 `sudo` 低权限用户（含后台保活与 NAS 挂载规范）
```bash
# 在后端开发机上创建专门跑 Agent 的低权限用户
sudo useradd -m -s /bin/bash agentdev
sudo passwd agentdev

# 关键（Linux 必做）：开启 systemd linger，否则退出 SSH 后 agentdev 的 t3 用户级后台服务会被自动杀掉！
sudo loginctl enable-linger agentdev

# 仅授予指定工作目录权限，绝对不加入 sudo / docker 正式组
sudo mkdir -p /srv/t3code
sudo chown -R agentdev:agentdev /srv/t3code
sudo chmod 700 /srv/t3code
```

> **NAS / TrueNAS NFS 挂载避坑**：
> * 若开发机系统盘偏小、需挂载 NAS（如 TrueNAS NFSv3）存放代码，推荐在 NAS 为 T3 单独新建带 **ZFS Quota 配额上限** 的数据集，UID/GID 与 `agentdev` 对齐并挂到 `/srv/t3code`（`700` 权限，仅放项目代码，并把 T3 的 `addProjectBaseDirectory` 指向 `/srv/t3code/projects`）；
> * **严禁将 `~/.t3`（SQLite WAL 数据库）放在 NFSv3 (`local_lock=none`) 上**，否则极易锁库或损坏，数据库与 CLI 二进制必须留在本地 SSD（体积通常不足 1 GB）。

### 2. 在后端开发机安装并登录所需 Harness
切换到 `agentdev` 用户，安装你日常使用的 CLI 工具并完成登录认证（注意将安装路径写入登录 shell 的 `PATH`，保证非交互 SSH 可直接调用）：
* **Google Antigravity**：运行 `curl -fsSL https://antigravity.google/cli/install.sh | bash` 安装独立 `agy` CLI（默认落 `~/.local/bin/agy`，桌面 App 不自带该 CLI）并运行 `agy acp --login`；
* **OpenAI Codex CLI**：安装 `codex`（Linux 可用 `npm install -g @openai/codex`）并运行 `codex login --device-auth`（无浏览器设备码认证）；
* **Claude Code / OpenCode**：按需安装。

### 3. 在 T3 Code 中接入多台后端开发机（两种模式对比与多网卡绑定）
T3 Code 严格遵守 **Host Ownership（就地执行）**——代码与 Agent 登录态永远留在各自开发机本地，接入有两种方式：
* **方式 A（推荐，支持手机直连）**：在后端 Linux 开发机上以 `agentdev` 身份安装并运行 `t3 service install` + `t3 up --lan --no-connect`（开发机 Tailscale 启动时挂 `tag:dev` 且**严禁加 `--accept-routes`**，并用 `sudo tailscale set --operator=agentdev` 授权）。
  * **多网卡避坑（如开发机同时有存储网段网卡与业务网段网卡）**：默认 `0.0.0.0` 时 `t3 pair` 可能优先选中存储网卡 IP；可在 `~/.config/systemd/user/t3code.service.d/10-overrides.conf` 中写入 `Environment=T3CODE_HOST=<业务LAN_IP>`（同时持久化 `T3CODE_TELEMETRY_ENABLED=false`、`DO_NOT_TRACK=1`），再运行 `tailscale serve --bg http://<业务LAN_IP>:3773` 暴露外网 HTTPS 入口，既隔离存储网卡又保留双路由。
* **方式 B（仅限桌面端 Remote SSH）**：在 Mac mini / Windows 上**单独生成一把专用 SSH 密钥**（如 `~/.ssh/id_ed25519_agent_hub`，不要复用个人 GitHub 主私钥），在桌面端 `Settings → Connections/Environments → Add environment → SSH` 填入 `agentdev@<linux-dev-tailscale-ip>`；注意 Remote SSH 隧道绑定在当前打开的桌面端进程上。
* 将本仓库 [`templates/agent-skill/dev-test-pr-sop.md`](../templates/agent-skill/dev-test-pr-sop.md) 放入各项目的 `AGENTS.md` / Skills 目录，统一约束 Antigravity 与 Codex 的开发、自测与汇报格式。

### 4. 同物理机（PVE）多 VM 场景的防火墙隔离（兼容旁路由透明代理与 SR-IOV VF）
如果开发机 VM、正式部署机 VM 与 Tailscale 广播节点运行在同一台 PVE 宿主机的同一网段，必须补上网络隔离（**若存在旁路由透明代理/定制 DNS，切忌修改开发机 DNS 或一刀切 `DROP` 整个私网段**）：
1. **PVE 宿主机防火墙（先加放行再开总开关防锁死）**：
   * 规则 1（置顶）：`in / DROP / 源 <开发机IP>`
   * 规则 2（保底）：`in / ACCEPT / 源 <家庭管理网段> / tcp / 8006,22`
   * 再在 **数据中心 → 防火墙 → 选项** 中启用防火墙总开关。
2. **正式部署机 VM**：
   * **使用 virtio 虚拟网卡时**：所有业务/存储虚拟网卡（如 `net0`、`net1`）都需在 VM **硬件** 页逐一勾选防火墙，保持输入/输出策略 `ACCEPT`（零副作用），添加置顶规则 **`in / DROP / 源 <开发机IP>`**；
   * **使用 SR-IOV VF（PCIe 网卡直通）时**：VF 流量绕过 PVE `vmbr0`，无法在 PVE VM 硬件页加防火墙，需直接在正式机 Linux 内核的 **`INPUT`** 链和 Docker 官方 **`DOCKER-USER`** 链（重要：Docker 映射端口会绕过普通 `INPUT` 链！）拦截 `<开发机IP>` 并用 `netfilter-persistent` 持久化；
   * **大改动前必做**：在 PVE 中为正式部署机 VM 打 **3 秒快照**并配置定时自动备份。
3. **开发机 VM（可选加厚）**：若使用 virtio 网卡，可添加精准 `out / DROP` 目标 `<部署机IP>`、`<PVE宿主机IP>`、`<主路由管理口IP>`，**完全放过旁路由透明代理与 DNS**。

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

## 阶段 D：本地 Linux 正式机安全部署（两套方案按需选一）

### 方案 1（更省心、零 Runner/零手写脚本）：`Komodo v2.4.0+` 全自动托管
适合硬件资源宽裕（内存 ≥ 4GB）、希望像现代化总控台一样统一管理容器日志、资源监控告警、版本审计并**自动拉取 GHCR 新镜像上线**的场景（也可选择更轻量的单容器面板 **`Dockge`** 配合手动/脚本更新；相比之下 Portainer CE 会将外部 Compose 标为只读且阉割 GitOps）：

1. **在正式机部署 `Komodo v2.4.0+`**（MongoDB 或 FerretDB compose 模板）：
   * **安全锁死**：Core（`9120`）与 Periphery（`8120`）同跑在正式机时，**绝不把 Periphery `8120` 端口映射到宿主机网卡**，仅由 Core 通过 Docker 内部网络经 Ed25519 PKI 认证直连；Web UI `9120` 仅限内网/Tailscale 本人访问。
   * 在 Komodo 中配置只读 `read:packages` 的 `ghcr.io` 凭证。
2. **省去 Self-Hosted Runner 与 `deploy.sh`**：
   * GitHub Actions 仅需执行 `build-and-push` Job，将成品镜像推至 `ghcr.io/<owner>/<repo>:latest` 与 `sha-<commit>`；
   * 在 Komodo UI 为每个项目建一次 Stack（指向仓库内的 `docker-compose.prod.yml`、填入正式机 `.env`、开启 **`auto_update = true`** 定时轮询 GHCR digest）。此后每次手动 Merge PR，云端打包完成、Komodo 纯出站自动拉取滚动更新，零公网入站端口；需要回滚时直接在 UI 切换历史 `sha-<commit>` Tag。
3. **如正式机需由受控运维台协助排障**：在正式机运行 `sudo tailscale up --hostname=linux-prod --advertise-tags=tag:prod --ssh`（**严禁 `--accept-routes`**），配合 ACL 的 `action: "check"` 实现每次 SSH 本人实时二次认证，并给 AI 仅签发受限 Komodo API Key。

---

### 方案 2（极简无数据库依赖）：私有 Self-Hosted Runner + 固定 `deploy.sh`

#### 1. 正式机目录与凭证隔离
在本地正式 Docker 宿主机上为每个项目创建固定目录（正式 `.env` 永远只存在于这里，不进 Git、不放开发机）：

```bash
sudo mkdir -p /opt/prod-apps/my-app
cd /opt/prod-apps/my-app
```

放入：
* [`templates/docker-prod/docker-compose.yml`](../templates/docker-prod/docker-compose.yml)（注意根据业务镜像内实际存在的工具调整 `healthcheck` 命令，`slim`/`distroless` 镜像通常不自带 `wget`）
* [`templates/docker-prod/deploy.sh`](../templates/docker-prod/deploy.sh)（执行 `chmod +x deploy.sh`）
* 正式机专属 `.env`（`chmod 600 .env`，包含正式 DB 密码与业务密钥）

#### 2. 登录私有 GHCR（使用只读 `read:packages` Token）
```bash
echo "<YOUR_GHCR_READ_ONLY_PAT>" | docker login ghcr.io -u <YOUR_GITHUB_USERNAME> --password-stdin
```

#### 3. 安装仅监听私有仓库的 GitHub Actions Self-Hosted Runner
在 GitHub 个人仓库的 `Settings → Actions → Runners → New self-hosted runner` 按官方提示安装，并打上标签 `home-prod-docker`：
* 该 Runner **只走纯出站 HTTPS** 连 GitHub，家用路由器无需开放任何端口；
* **严禁将此 Runner 注册到任何 Public 仓库**（只允许绑定你本人独占的 Private 仓库）。

---

## 端到端日常使用流程（4 步闭环）

1. **下发任务**：在 Windows（或手机 T3 Code App）选定开发机与 Antigravity / Codex，发出需求；
2. **监控与审批**：手机打开 T3 Code App 看进度大盘，关键命令点审批；
3. **审查与合并**：Agent 完成编码与隔离测试后自动提 GitHub PR 并附结构化测试汇报 → 你在手机/电脑确认无误，点击 **Merge 到 `main`**；
4. **安全上线**：GitHub 云端构建镜像推私有 GHCR → 本地正式机自动拉取镜像执行 `deploy.sh` 滚动更新 → 通过 `/health` 探针校验后发上线通知（健康检查失败则自动回滚至上一个镜像版本）。
