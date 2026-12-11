# VPN（Xray VLESS-XHTTP）集成说明

> 分支：`deploy/workbuddy` · 更新：2026-12-02 · 维护人：zeek.zhao
> 来源：参考 `zeek-zhao/ai-server` 分支 `deploy/workbuddy-subdomain` 的 Xray VLESS-XHTTP 实现。

## 1. 概述

把 AI DevBox 原本独立的 Xray VPN 服务，集成进 devbox 镜像，形成单一容器同时提供
终端 / 文件 / DSH / Magpie / **VPN**。做法采用**增量镜像**，不重建 devbox 的 4.88GB 工具链。

| 项 | 值 |
|----|----|
| 协议 | VLESS over XHTTP |
| Xray 版本 | 26.11.9（从 `ghcr.io/xtls/xray-core:latest` 提取静态二进制） |
| 容器内监听 | `0.0.0.0:10000` |
| 公网入口 | `https://<PUBLIC_HOST>/vless/`（PUBLIC_HOST 由部署环境注入） |
| 网关路径 | Caddy `/vless/*` → `127.0.0.1:10000`（置于 `forward_auth` 之前，免网页登录鉴权） |
| UUID | 由凭证库按场景生成并持久化（不内置固定值，重启沿用）；可用 `VLESS_UUID` 或 values.yaml 覆盖 |
| XHTTP path | `/vless`（可用 `VLESS_PATH` 覆盖） |
| 鉴权 | 仅 UUID；routing 阻断私网段（内联 CIDR，不依赖 geoip.dat） |

## 2. 目录结构

```
solutions/devbox/
├── Dockerfile                  # 唯一镜像定义：源码链 final + 快速 deploy（含 xray + render-config）
└── entrypoint-vpn.sh           # 入口：渲染配置 → 起 Xray → exec 原 entrypoint
solutions/devbox/config/        # 配置源（只读挂载到 /run/wb-config）
├── values.yaml                 # 唯一事实源（uuid/path 等，敏感不入库）
├── values.default.yaml         # 镜像内置默认值（VPN 开箱可用）
├── manifest.yaml               # 声明 xray config / Caddyfile 的落位与权限
├── vpn/{xray-config.json.tpl,Caddyfile}   # 配置模板（启动时渲染，不再构建期写入镜像）
└── devbox/{gitconfig,tokens.env}.tpl
develop/devbox/workbuddy/scripts/
├── build-workbuddy.sh          # 构建 + 时间戳 tag 轮转
└── start-devbox.sh             # supervisor 拉起，默认 workbuddy:latest + 配置只读挂载
```

> **变化（2026-12-02）**：`docker/xray/config.json` 与 `docker/caddy/Caddyfile` 已迁为
> `solutions/devbox/config/vpn/` 下的模板，容器启动时由 `render-config` 渲染到 `/etc/devbox/...`。
> 改 UUID/path 只需改 `values.yaml` 并重启容器，**无需重建镜像**。

## 3. 为什么是增量镜像（体积优化）

- 原 devbox 镜像含 Node/Go/Bun/Chrome/playwright 等 4.88GB 工具链，完整重建耗时且易因外网下载失败。
- 增量方案：`FROM ghcr.io/zeek-zhao/devbox:latest`，多阶段从 xray 官方镜像 COPY 静态二进制。
- 实测最终镜像 `4.95GB`，比基座仅 **+67MB**（34MB Xray 二进制 + 层元数据），构建耗时数秒。
- Xray 为静态链接 ELF，无需 apt 安装任何依赖；routing 规则改用内联私网 CIDR，去掉对 `geoip.dat` 数据文件的依赖（精简镜像无该文件）。

## 4. 构建与 tag 策略

```bash
cd /workspace/ai-docker/develop/devbox/workbuddy
./scripts/build-workbuddy.sh
```

规则（`build-workbuddy.sh`）：
1. 每次构建打两个 tag：`workbuddy:YYYYMMDD-HHMM`（精确到分，如 `20261202-1711`）+ `workbuddy:latest`。
2. 只保留最近 **3** 个时间戳 tag，更早的自动删除。
3. `workbuddy:latest` 始终指向本次最新镜像。
4. 构建清单追加到 `/run/devbox/workbuddy-builds.log`（时间 / tag / digest）。

环境变量：`WB_IMAGE`（镜像名，默认 workbuddy）、`WB_KEEP`（保留数，默认 3）、`WB_BUILD_LOG`。

## 5. 启动与运行

- supervisor `program:workbuddy-devbox` 调用 `start-devbox.sh`，默认 `DEVBOX_IMAGE=workbuddy:latest`。
- 回退原镜像：`DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox:latest`（此时无 VPN）。
- `entrypoint-vpn.sh` 流程：渲染 Xray 配置 → `xray -test` 校验 → 后台启动 → 写 `/run/devbox/xray/status.json` → exec 原 entrypoint。
- 状态文件 `status.json` 供门户 `/vpn` 页与 `/vpn/api/status` 动态读取。

## 6. 验证记录（2026-12-02，公网域名实测）

- 容器内 Xray 进程运行，监听 `*:10000`；`status.json` = running:true。
- Caddy：`/login` 200、`/term/` 302、`/file-share/` 302（原有服务不受影响）。
- `/vless/` 经 Caddy 返回 **400**，与直连 `127.0.0.1:10000` 响应完全一致（含特征头 `X-Padding`、`Access-Control-Allow-Origin: *`），
  证明请求正确反代到 Xray、forward_auth 已绕过、协议栈工作正常（400 = 拒绝非法握手，符合预期）。
- Caddyfile `caddy validate` = Valid；Xray `-test` = Configuration OK。
- 门户 `/vpn` 页无占位符残留，状态「服务运行中」；`/vless/` 经门户透传返回 400。

## 7. 客户端接入

见门户 `/vpn` 页（连接参数 + 单一二维码 + 导入步骤）。要点：
- 地址 `https://<PUBLIC_HOST>`（PUBLIC_HOST 由部署环境注入），端口 `443`，TLS 开，UUID 见上。
- **传输以 WebSocket 为主**（`network: ws`，path `/vws?sharecode=…`，Xray inbound :10001），
  v2rayN / Clash Meta / Clash Verge / NekoRay / Shadowrocket 全版本原生支持。
- **XHTTP 回退**（`network: xhttp`，path `/vless/?sharecode=…`，:10000）：仅 `auto`/默认模式可用；
  `stream-up`/`stream-down` 经本发布网关会超时。独立端点 `/vpn/sub/vless-xhttp.txt` 供需要的客户端取用。
- 公网域名由发布网关终结 TLS；门户把 `/vws` 直连容器 Xray WS（bridge IP，绕过 Caddy），`/vless` 经 Caddy 反代；两路径均免网页登录鉴权。
- **单一二维码**：全局/局部合并为一个 Clash 订阅（`/vpn/sub/clash.yaml`，默认 `mode: rule`，含 `GLOBAL`/`PROXY` 策略组），
  订阅含两个节点：`AI-DevBox-WS`（默认，WS）+ `AI-DevBox-XHTTP`（回退）。导入后在客户端顶部「模式」切换
  `Global`（全局）/ `Rule`（智能分流），无需二次扫码。旧 `clash-global.yaml` / `clash-rule.yaml` 保留为同内容别名。

> 为什么从 XHTTP 改 WS：实测 v2rayN 默认 XHTTP 模式会 "net/http TLS 超时"，旧版 Clash Meta 无法识别 `network: xhttp`；
> XHTTP 把 `?sharecode=` 塞进 path 后客户端拼接 session id 的处理也各不相同。WS 把 sharecode 放在 query、path 固定 `/vws`，兼容性最佳。

### 7.1 订阅鉴权（重要）

Xray 隧道本身一直可用（真实客户端实测握手/转发正常），此前"VPN 无法正常使用"的根因在**订阅导入**：
订阅端点原位于 L2 登录守卫之后，Clash/v2rayN 抓取时拿到 `302 → /login` 的 HTML，导入失败。
现改为：

| 项 | 说明 |
|---|---|
| 订阅路径 | `/vpn/sub/*`，**前移到 L2 守卫之前**，不做网页会话校验 |
| 鉴权方式 | URL 携带 `?sub=<SUB_TOKEN>&sharecode=<分享码>`；SUB_TOKEN 由 `session.secret` 派生，随二维码下发 |
| 无 token 请求 | 返回 403（公网实测确认） |
| sharecode | 穿过发布网关 L1 鉴权；WS 用 query（`/vws?sharecode=…`），XHTTP 用 path（`/vless/?sharecode=…`） |

因此订阅链接 = 凭证本身，请勿公开转发。轮换会话密钥/分享码/UUID 后需重新扫码导入。

## 6b. 订阅修复验证（2026-12-02，真实客户端 + 浏览器 MCP）

### 6b.2 WS 传输修复 v2rayN/Clash（2026-12-02（二），公网实测）

- **症状/根因**：v2rayN 可导入、TCP 测试通但 `net/http TLS 超时`；Clash Meta 无法导入。
  实测 XHTTP `stream-up`/`stream-down` 经发布网关超时（仅 `auto`/默认可用），旧 Clash Meta 不支持 `network: xhttp`。
- **WS 端到端**：公网订阅取回 `vless://…type=ws#AI-DevBox-WS`，真实 Xray 26.11.9 客户端经公网网关连 `ipinfo.io`
  → 返回合法 JSON（SG 出口 AS132203），日志 `accepted tcp:ipinfo.io:443 [proxy]`。
- **XHTTP 回退 E2E**：`vless-xhttp.txt` 的 auto 模式客户端同样连通。
- **订阅/页面**：公网 `clash.yaml` → 200，2 节点（WS 主 + XHTTP 回退）、23 条规则、YAML 合法；sing-box `transport.type=ws`；
  Playwright 渲染 `/vpn` 显示 `VLESS-WS / VLESS-XHTTP`、路径含 `/vws`、两枚二维码、无占位符。

### 6b.1 订阅鉴权修复验证（2026-12-02）

- **根因复现**：无网页会话抓取 `/vpn/sub/clash-global.yaml` → `302 → /login`（HTML），Clash 无法导入；
  `/vless/?sharecode=` 经公网网关返回 400 + X-Padding（Xray 协议层拒绝非法握手，证明隧道路径正常）。
- **修复后（公网实测）**：带 `?sub=<token>&sharecode=` 抓取 `/vpn/sub/clash.yaml` → **HTTP 200 + 合法 YAML**；
  不带 token → **403**；`vless.txt` → 正确的 `vless://` 链接。
- **真实 Xray 客户端 E2E**：从容器提取 Xray 26.11.9 二进制作客户端，导入公网订阅里的 vless URI，
  经 socks 入口请求 `ipinfo.io` → 日志 `accepted tcp:ipinfo.io:443 [socks >> proxy]`，返回合法 JSON，隧道转发正常。
- **浏览器验证（Playwright MCP）**：`/vpn` 页状态「服务运行中」、单个 Clash 二维码 + 单 vless 节点二维码、
  无旧 Global/Rule 切换按钮、订阅 URL 含 token、YAML 校验含 `GLOBAL`+`PROXY` 组与 23 条分流规则。

### 6b.3 Clash Meta 导入后报 xhttp-opts 类型错误（2026-12-02（三））

- **症状**：Clash Meta 能导入订阅，但报错 `proxy 1: 'xhttp-opts.path' expected type 'string', got unconvertible type '[]interface {}','xhttp-opts.headers[Host]' expected type 'string', got unconvertible type '[]interface {}'`。
- **根因**：`clashYaml()` 里 XHTTP 回退节点的 `xhttp-opts.path` 与 `headers.Host` 写成了 YAML 数组（`- value`），
  Mihomo 内核要求它们是**字符串标量**。用真实 Mihomo v1.19.34 内核 `-t` 复现：仅把这两项改回数组即复现同样报错，改回字符串即通过。
- **修复**（`portal/server.js` 的 `clashYaml()`）：`path: "<xpath>"`、`headers: { Host: <host> }` 均为标量字符串。
- **验证**：下载真实 Mihomo v1.19.34 内核，对公网网关返回的 `clash.yaml` 跑 `mihomo -t -f` → `test is successful`；
  旧数组格式 → 复现原报错 `test failed`。WS 主节点与 XHTTP 回退节点均校验通过。

### 6b.2 Clash Meta 扫码「不支持的 URL」修复（2026-12-02（二））

- **症状**：v2rayN 扫码导入正常；Clash Meta / Clash Verge 扫 Clash 码提示「不支持的 URL」，无法下载订阅。
- **根因**：Clash 二维码原编码 `clash://install-config?url=<编码后的订阅URL>`。该 scheme 是 Clash for Windows
  私有安装深链，Clash Meta（Mihomo）内核的「扫描订阅码」只识别**纯 http(s) 订阅 URL**，扫到 `clash://` 即判为不支持。
- **修复**（`portal/vpn.html`）：Clash 二维码改为直接编码**纯 https 订阅链接**（`SUB_INSTALL = SUB_URL`）；
  另保留 `clashmeta://install-config?url=` 深链作为「复制 Meta 安装链接」备选按钮，兼容需在客户端内深链打开的场景。
- **验证（Playwright）**：渲染后 `SUB_INSTALL` = `https://…/vpn/sub/clash.yaml?sub=…&sharecode=…`（纯 https，无 `clash://` 前缀）；
  两枚二维码均正常渲染、无占位符残留；公网带 token 抓订阅 200、无 token 403。

## 8. 变更安全提示

- UUID 为联调默认值，长期/公网使用请用 `VLESS_UUID` 环境变量注入随机 UUID 后重建并重新发布。
- 本说明与导航页 `/vpn` 页均不暴露 web 登录口令；DevBox 口令仍见 `start-devbox.sh`（建议改为 env 注入强口令）。
