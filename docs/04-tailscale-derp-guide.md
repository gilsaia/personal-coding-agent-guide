# 04. 国内环境 Tailscale 外网加速指南（自建私有 DERP）

在国内使用 Tailscale 时，最常见的痛点是：**局域网内很快，但出门切 4G/5G 后外网速度极慢甚至断连**。原因并不是 Tailscale 协议本身慢，而是运营商对称 NAT 导致 P2P 打洞失败后，流量被迫绕道位于海外的 Tailscale 官方 DERP 中继节点。

只要在国内便宜 VPS 上自建一个 **私有 DERP 中继节点**，即可让外网延迟从 300ms+ 降到 **20~40ms**，彻底打通手机与 PC 的安全高速直连。

---

## 一、自建网络方案横向对比

| 方案 | 运维成本 | 稳定性与客户端生态 | 推荐场景 |
| :--- | :--- | :--- | :--- |
| **官方 Tailscale 控制面 + 国内 VPS 自建私有 DERP** | **极低**（10 分钟配好，基本免维护） | **最高**（官方全平台 App 开箱即用，原生支持 `t3 up --tailscale` 与 HTTPS 证书） | **90% 个人开发者的首选** |
| **Headscale + 自建 DERP** | 较高（需维护控制面升级、Web UI 及 iOS 自定义 URL） | 高（但生态跟进略滞后） | 对海外控制面有强隐私洁癖的极客 |
| **EasyTier**（Rust 开源异地组网） | 低 | 较好（国内打洞优化出色，但缺少 Tailscale Serve/工具原生集成） | 备选纯开源国内组网方案 |

---

## 二、准备一台国内 VPS（极低配置即可）

* **配置要求**：1C1G / 1C2G 国内轻量云服务器即可（如阿里云/腾讯云等，几十~百元/年），带宽建议 `≥ 3~5 Mbps`（编码控制台流量极小，足够流畅）。
* **端口规划（避开未备案 80/443 限制）**：
  * 如果你**没有备案域名**：绝对不要监听 `80` 或 `443` 端口（国内云厂商会直接拦截），改用一个高位 TCP 端口（例如 `28443`）+ 一个 UDP STUN 端口（例如 `3478`），使用**自签证书 + `CertName` SHA-256 指纹**。
  * 如果你**已有备案域名**：正常申请 Let's Encrypt 证书即可。
* **安全组 / 防火墙放行**：仅放行你规划的 `DERPPort`（TCP，如 `28443`）和 `STUNPort`（UDP，如 `3478`）。

---

## 三、部署带防白嫖鉴权的私有 DERP（原生 Go 编译版 / Docker 版二选一）

> **核心安全要点：必须开启防白嫖鉴权（`--verify-clients=true` / `DERP_VERIFY_CLIENTS=true`）！**
> 否则任何扫描公网的陌生人都可以拿你的国内 VPS 当免费中继白嫖流量。开启该选项需要**在 VPS 宿主机上同时运行 `tailscaled` 并登录你自己的 Tailscale 账号**。
>
> **国内云主机避坑经验**：实测国内部分云主机直接 `curl https://tailscale.com/install.sh` 容易超时，且拉取 Docker Hub 镜像经常卡住；但官方软件源 **`pkgs.tailscale.com`**、`controlplane.tailscale.com` 与 Go 国内代理 **`goproxy.cn`** 通常可直连。因此国内 VPS 更推荐直接用 **方式 A（原生 Go 编译官方 `derper` + `systemd`）**，零 Docker 依赖、内存仅几十 MB、版本天然与最新 Tailscale 对齐。

### 步骤 1：在 VPS 宿主机安装并登录 Tailscale（以 Debian / Ubuntu 为例）
```bash
# 若 curl -fsSL https://tailscale.com/install.sh 超时，直接走官方 apt 源 pkgs.tailscale.com：
sudo mkdir -p --mode=0755 /usr/share/keyrings
CODENAME="$(. /etc/os-release && echo "$VERSION_CODENAME")"
curl -fsSL "https://pkgs.tailscale.com/stable/debian/${CODENAME}.noarmor.gpg" \
  | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null
curl -fsSL "https://pkgs.tailscale.com/stable/debian/${CODENAME}.tailscale-keyring.list" \
  | sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null
sudo apt-get update && sudo apt-get install -y tailscale

sudo systemctl enable --now tailscaled
sudo tailscale up --hostname=cn-private-derp
```
*(确保 `sudo tailscale status` 在线，且 `/var/run/tailscale/tailscaled.sock` 存在。)*

> **必做维护项**：登录完成后立刻前往 [Tailscale Admin Console → Machines](https://login.tailscale.com/admin/machines)，给这台 DERP 节点点击 **Disable key expiry**（关闭密钥过期，防止 180 天后掉线导致防白嫖鉴权中断），并挂上零出站的 **`tag:derp`**。

### 步骤 2：生成自签证书（免备案 IP 模式）
假设你的 VPS 公网 IP 为 `1.2.3.4`，这里直接使用公网 IP 作为 `DERP_DOMAIN` / `HostName`（不走公网 DNS，客户端通过 `IPv4` + `CertName` 指纹校验；**避免使用 `.local` 后缀**，防止 macOS/iOS 触发 mDNS 解析干扰）：

```bash
export VPS_IP="1.2.3.4"
sudo mkdir -p /etc/derper/certs

sudo openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 -nodes \
  -keyout "/etc/derper/certs/${VPS_IP}.key" \
  -out "/etc/derper/certs/${VPS_IP}.crt" \
  -subj "/CN=${VPS_IP}" \
  -addext "subjectAltName=IP:${VPS_IP}"
sudo chmod 600 "/etc/derper/certs/${VPS_IP}.key"
```

计算该证书的 `sha256-raw` 指纹（供 Tailscale ACL 的 `CertName` 使用）：
```bash
openssl x509 -in "/etc/derper/certs/${VPS_IP}.crt" -outform DER | sha256sum | awk '{print "sha256-raw:" $1}'
```
记下输出的 `sha256-raw:xxxxxxxxxxxxxxxx...`。

### 步骤 3（推荐）：方式 A — 原生 Go 编译官方 `derper` + `systemd`
```bash
# 安装较新版本 Go（Debian 13 可用 trixie-backports 获取新版 golang-go）
sudo apt-get install -y golang-go

# 通过国内 goproxy.cn 直接编译最新官方 derper
sudo GOPROXY=https://goproxy.cn,direct GOBIN=/usr/local/bin go install tailscale.com/cmd/derper@latest

# 创建 systemd 服务（把 1.2.3.4 替换为你的公网 IP）
sudo tee /etc/systemd/system/derper.service >/dev/null <<'EOF'
[Unit]
Description=Tailscale Private DERP Relay Server
After=network-online.target tailscaled.service
Wants=network-online.target tailscaled.service

[Service]
Type=simple
ExecStart=/usr/local/bin/derper \
  --hostname=1.2.3.4 \
  --certmode=manual \
  --certdir=/etc/derper/certs \
  --a=:28443 \
  --http-port=-1 \
  --stun=true \
  --stun-port=3478 \
  --verify-clients=true
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now derper
sudo journalctl -u derper -n 15 --no-pager
```
日志里会自动打印出校验通过的 `CertName: "sha256-raw:..."` 与 `serving on :28443 with TLS`。

### 步骤 3（备选）：方式 B — 使用 Docker 容器启动
如果 VPS 访问 Docker Hub 畅通，也可复制本仓库 [`templates/derp/docker-compose.yml`](../templates/derp/docker-compose.yml) 到 `~/derper/docker-compose.yml`（将证书放 `./certs` 并替换 `DERP_DOMAIN` 为公网 IP）后启动：

```bash
docker compose up -d
docker compose logs -f
```
> **排障提示**：
> 1. 如果日志报 `tailscaled` 版本不匹配或校验失败，请同时更新 VPS 宿主机 `tailscale` 与容器镜像（`docker compose pull && docker compose up -d`）；
> 2. 极少数 Linux 内核/SELinux 环境对只读挂载（`:ro`）的 Unix socket 会拒绝 `connect()`，如遇权限报错可去掉 `tailscaled.sock` 卷末尾的 `:ro`。

---

## 四、在 Tailscale 管理后台配置零信任 ACL + `derpMap`

打开 [Tailscale Admin Console → Access Controls](https://login.tailscale.com/admin/acls)，参考 [`templates/tailscale/acl-derpmap.jsonc`](../templates/tailscale/acl-derpmap.jsonc)。**切忌长期保留默认全通规则 `{"src": ["*"], "dst": ["*"], "ip": ["*"]}`**，建议同步配置 `tagOwners`、`autoApprovers` 与最小权限 `grants`（把公网 DERP 节点挂 `tag:derp` 并保持零出站）：

```jsonc
{
  "tagOwners": {
    "tag:derp":   ["autogroup:admin"],
    "tag:subnet": ["autogroup:admin"],
    "tag:dev":    ["autogroup:admin"],
    "tag:prod":   ["autogroup:admin"]
  },
  "autoApprovers": {
    "routes": {
      // 如有内网 Subnet 广播节点，填你的实际局域网段，避免打 tag:subnet 后路由失活
      "10.0.0.0/16": ["tag:subnet"]
    }
  },
  "grants": [
    {
      // 仅你本人的个人操作设备（不打 Tag）可访问所有主机与内网子网；
      // 服务器 Tag 不放入 src（除下方仅放行 DERP/STUN 鉴权外），默认零主动出站
      "src": ["autogroup:member"],
      "dst": ["autogroup:self", "tag:dev", "tag:prod", "tag:subnet", "tag:derp", "10.0.0.0/16"],
      "ip": ["*"]
    },
    {
      // 关键避坑：开启 --verify-clients=true 时，必须让带 Tag 节点对 tag:derp 可见，
      // 否则带 Tag 节点连私有 DERP 会报 `derp.Recv(derp-901): EOF` 被拒绝；
      // 仅放行 DERP/STUN 端口，tag:derp 依然不在 src 中（保持零出站）
      "src": ["tag:dev", "tag:prod", "tag:subnet"],
      "dst": ["tag:derp"],
      "ip":  ["tcp:28443", "udp:3478"]
    }
  ],
  "derpMap": {
    // 建议先设为 false（保留官方节点作灾备）；验证完全稳定后可按需改为 true
    "OmitDefaultRegions": false,
    "Regions": {
      "901": {
        "RegionID": 901,
        "RegionCode": "cn-home",
        "RegionName": "China Private DERP",
        "Nodes": [
          {
            "Name": "901a",
            "RegionID": 901,
            "HostName": "1.2.3.4",
            "IPv4": "1.2.3.4",
            "DERPPort": 28443,
            "STUNPort": 3478,
            "CertName": "sha256-raw:替换为你的证书SHA256指纹"
          }
        ]
      }
    }
  }
}
```

> **提示**：自定义 RegionID 必须在 `900–999` 范围内。

---

## 五、验证是否生效

在你的 Mac mini、Windows PC 或 Linux 开发机上依次运行：

```bash
# 1. 检查最近 DERP 与延迟
tailscale netcheck

# 2. 官方端到端 DERP 诊断（同时验证 TLS、CertName 指纹、STUN 与防白嫖鉴权）
tailscale debug derp 901
```

检查输出中是否出现：
1. `Nearest DERP: China Private DERP`（延迟通常从海外 160~300ms 降至 **20~40ms**）；
2. `tailscale debug derp 901` 显示 `Successfully established a DERP connection` 且返回 `IPv4 STUN response`（其中 80 端口 Warning 与纯 IPv4 机器的 IPv6 Error 属正常现象）；
3. 用 `tailscale status --json` 可确认各在线节点的 `Relay` 已切到 `cn-home`。

至此，你的全端 Tailscale 私有内网就已经达到国内秒连且零信任隔离的水准。
