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

## 三、部署带防白嫖鉴权的私有 DERP（Docker 版）

> **核心安全要点：必须开启 `DERP_VERIFY_CLIENTS=true`！**
> 否则任何扫描公网的陌生人都可以拿你的国内 VPS 当免费中继白嫖流量。开启该选项需要**在 VPS 宿主机上同时运行 `tailscaled` 并登录你自己的 Tailscale 账号**，然后将 `/var/run/tailscale/tailscaled.sock` 只读挂载进 DERP 容器。

### 步骤 1：在 VPS 宿主机安装并登录 Tailscale
```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
```
*(确保 `sudo tailscale status` 正常在线，并且 `/var/run/tailscale/tailscaled.sock` 存在。)*

### 步骤 2：生成自签证书（免备案 IP 模式）
假设你的 VPS 公网 IP 为 `1.2.3.4`，这里直接使用公网 IP 作为 `DERP_DOMAIN` / `HostName`（不走公网 DNS，客户端通过 `IPv4` + `CertName` 指纹校验；**避免使用 `.local` 后缀**，防止 macOS/iOS 触发 mDNS 解析干扰）：

```bash
export VPS_IP="1.2.3.4"
mkdir -p ~/derper/certs
cd ~/derper

openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 -nodes \
  -keyout "certs/${VPS_IP}.key" \
  -out "certs/${VPS_IP}.crt" \
  -subj "/CN=${VPS_IP}" \
  -addext "subjectAltName=IP:${VPS_IP}"
```

计算该证书的 `sha256-raw` 指纹（供 Tailscale ACL 的 `CertName` 使用）：
```bash
openssl x509 -in "certs/${VPS_IP}.crt" -outform DER | sha256sum | awk '{print "sha256-raw:" $1}'
```
记下输出的 `sha256-raw:xxxxxxxxxxxxxxxx...`。

### 步骤 3：使用模板启动容器
复制本仓库的 [`templates/derp/docker-compose.yml`](../templates/derp/docker-compose.yml) 到 `~/derper/docker-compose.yml`，将 `DERP_DOMAIN` 改为你的 VPS 公网 IP 并按需调整端口后启动：

```bash
docker compose up -d
docker compose logs -f
```
看到正常监听端口且无 socket 连接报错即部署成功。

> **排障提示**：
> 1. 如果日志报 `tailscaled` 版本不匹配或校验失败，请同时更新 VPS 宿主机 `tailscale` 与容器镜像（`docker compose pull && docker compose up -d`）；
> 2. 极少数 Linux 内核/SELinux 环境对只读挂载（`:ro`）的 Unix socket 会拒绝 `connect()`，如遇权限报错可去掉 `tailscaled.sock` 卷末尾的 `:ro`。

---

## 四、在 Tailscale 管理后台配置 `derpMap`

打开 [Tailscale Admin Console → Access Controls](https://login.tailscale.com/admin/acls)，参考 [`templates/tailscale/acl-derpmap.jsonc`](../templates/tailscale/acl-derpmap.jsonc) 添加 `derpMap`：

```jsonc
{
  "derpMap": {
    // 建议先设为 false（保留官方节点作灾备）；验证完全稳定后可按需改为 true 强制只走自建节点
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

在你的 Mac mini、Windows PC 或 Linux 开发机上运行：

```bash
tailscale netcheck
```

检查输出中是否出现：
1. `Nearest DERP: China Private DERP`（且延迟明显低于海外节点，通常在 20~50ms）；
2. 用 `tailscale ping <另一台设备的Tailscale IP>` 验证连通性（先走 `via DERP(cn-home)`，打洞成功后自动切 `direct`）。

至此，你的全端 Tailscale 私有内网就已经达到国内秒连水准。
