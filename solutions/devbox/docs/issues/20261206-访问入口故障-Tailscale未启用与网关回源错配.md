# 20261206 访问入口故障：Tailscale 未启用 + 发布网关回源协议错配

> 编号：R35（登记于 `../03-风险登记.md`） · 日期：2026-12-06 · 维护人：zeek.zhao
> 镜像：`ghcr.io/zeek-zhao/devbox:latest` revision `67c288d` · 验证容器：`devbox-v13`
> 性质：**部署/平台侧配置问题，非镜像服务故障**——容器内部 6 项服务实测全部正常。

## 1. 现象

用户反馈三个入口异常：

| 入口 | 用户现象 | 实测结论 | 层面 |
|---|---|---|---|
| 局域网 `https://127.0.0.1:8080` | 可用 | 6/6 服务正常（首页/终端/文件/系统/DSH/Magpie） | ✅ 容器正常 |
| workbuddy 域名（裸域名） | 打不开 | **403「链接不完整」**（发布网关返回） | 发布网关 |
| workbuddy 域名（带 sharecode 登录后） | 首页能开、服务打不开 | 首页 200，所有子路径 **400** | 发布网关 |
| Tailscale IP `100.89.86.47:8080` | 打不开 | tailnet 显示 `devbox-3 offline`；新容器 `ENABLE_TAILSCALE=0`，tailscaled 未启动 | 部署配置 |

## 2. 根因

### 2.1 Tailscale 100.x 不通（部署配置，已在沙箱复现并验证修复）

- 新容器 `devbox-v13` 以 `docker run` 方式启动，**未传 `ENABLE_TAILSCALE=1`**（compose 默认 `${ENABLE_TAILSCALE:-0}`），
  启动日志明确 `[entrypoint] tailscale 未启用（ENABLE_TAILSCALE=0）`，`tailscaled` 未运行，无 100.x 地址。
- tailnet 节点列表实证：`100.89.86.47 devbox-3 offline, last seen 22m ago`——用户访问的正是这个**已离线的旧节点**；
  旧实例停止后该 IP 不再指向任何在线设备。用户真机 `100.76.14.101 zeek-zhao windows` 在线，说明真机已在同一 tailnet，访问端无问题。
- **关键**：无线上解锁依赖——`values.yaml` 的 auth key 有效，沙箱实测可用（见 §4）。

### 2.2 workbuddy 域名服务 400（发布网关回源协议错配，非本仓库可修）

浏览器与 curl 双重复现的链路：

```
GET /?sharecode=<码>          → 302 /login（网关放行，portal 要求登录）
POST /login                   → 302 /，下发 wb_auth + __wb_rsc cookie
GET /                         → 200（首页导航正常，body ~10667B）
GET /term/ /dsh/ /magpie/ /file-share/ /sys-share/ /_auth/status
                              → 400  "Client sent an HTTP request to an HTTPS server."
                                     Server: CloudStudio Gateway
```

- **（已更正）真正根因**：`portal/server.js` 原用 `http.request()` 明文反代到 DevBox Caddy:8080，
  而 Caddy 在 `ENABLE_TLS=1`（默认）时对该端口启用自签 TLS、只收 HTTPS，
  明文 HTTP 命中即回 `Client sent an HTTP request to an HTTPS server.`；400 经 portal/网关透传给用户。
  `Server: CloudStudio Gateway` 只是网关透传上游错误时保留的头，**不代表错误由网关产生**。
  初版曾误判为「平台网关回源错配、平台侧无法修」，二次深挖推翻——根因在本仓库代码，已修复。
- 反证：`curl http://127.0.0.1:8080/` 复现 400，而 `curl -k https://127.0.0.1:8080/` 正常（302）；
  首页因由 portal 直接返回 HTML、不触发反代，故能开。
- 首页卡片 `path`（`/term/` `/dsh/` `/magpie/`）为相对路径，写法正确，非卡片链接问题。
- 裸域名 403「链接不完整」由网关 L1 鉴权返回，必须带完整 `?sharecode=` 链接。

## 3. 修复

### 3.1 Tailscale：真机启用补丁（本仓库可交付，见 §5 落地清单）

三要素缺一不可：

1. `ENABLE_TAILSCALE=1`（`docker-compose.yml` 默认 `:-0`，必须显式打开；`.env.example` 已写 1，用 compose + `.env` 即可）；
2. auth key：环境变量 `TS_AUTHKEY` 或渲染产物 `~/.config/devbox/tailscale-authkey`
   （`values.yaml` 的 `devbox.tailscale.authKey` 启动时渲染，0600）；
3. state 持久化：命名卷 `devbox-tailscale:/var/lib/tailscale`（compose 已配），重建免重登录。

`docker-compose.yml` 对应片段（已具备，确认 `.env` 注入即可）：

```yaml
environment:
  ENABLE_TAILSCALE: "1"
  TS_HOSTNAME: "devbox-<宿主名>"   # 留空则自动生成 devbox-<宿主>-<6位>
volumes:
  - devbox-tailscale:/var/lib/tailscale
```

一键启用（在 `solutions/devbox/` 目录，`cp .env.example .env` 后确认 `ENABLE_TAILSCALE=1`）：

```bash
cd solutions/devbox
grep '^ENABLE_TAILSCALE=' .env     # 期望 =1
docker compose -p devbox up -d
docker exec devbox tailscale --socket=/run/devbox/tailscaled.sock status --json \
  | jq '{state:.BackendState, ips:.Self.TailscaleIPs, host:.Self.HostName}'
```

验收：`BackendState=Running` 且 `Self.TailscaleIPs` 含 100.x；从已加入同一 tailnet 的设备访问 `http://<新100.x>:8080/`。
**注意**：新实例会拿到**新的** 100.x（旧 `100.89.86.47` 属已离线旧节点），请以 `tailscale ip -4` 实得地址为准，
或用 `TS_HOSTNAME` + `TAILSCALE_API_KEY` 让 `ts-cleanup` 清理同名旧节点后复用固定名。

### 3.2 workbuddy 域名服务 400：代码已修复（本仓库）

`portal/server.js` 改为**协议感知反代**（详见 `develop/devbox/workbuddy/docs/网关回源400-平台支持说明.md`）：

- `lib/portal-core.js` 新增纯函数 `upstreamProtocol({ port, caddyPort, enableTls })`：
  Caddy 端口 + TLS 开 → `https`；VPN WS 端口（10001，Xray 明文）→ 恒 `http`。
- `server.js` 新增 `upstreamRequest()`，三处反代（静默登录 / 页面反代 / WebSocket 反代）统一改用：
  Caddy 走 `https.request` + 忽略自签证书校验，VPN WS 仍走 http。
- 开关 `UPSTREAM_TLS`（默认 1，与镜像 `ENABLE_TLS` 对齐）；启动日志打印上游协议。

**部署侧动作**：用修复后的 portal 代码重启发布应用（重新发布或更新 portal 进程），验收子路径不再 400。
裸域名 403 仍需带完整 `?sharecode=` 链接（属 L1 鉴权，正常行为）。
若平台方询问，用 `网关回源400-平台支持说明.md` §5 口径答复——**无需平台介入**。

## 4. 验证（沙箱实测，2026-12-06）

| 验证项 | 方法 | 结果 |
|---|---|---|
| auth key 有效性 | 容器内 `tailscaled --tun=userspace-networking` + `tailscale up --authkey=<values.yaml 值>` | ✅ `up` 退出码 0 |
| 上线状态 | `tailscale status --json` | ✅ `BackendState=Running`，`Self.TailscaleIPs=[100.94.235.54, fd7a:…]`，`HostName=devbox-sandbox-verify` |
| tailnet 连通 | `tailscale ping 100.76.14.101`（用户真机） | ✅ `pong … via DERP(sin)`（多次 354ms~1s） |
| 服务入口可达 | `ss -tlnp \| grep :8080` | ✅ Caddy 监听 `*:8080`，100.x 流量可达 |
| 旧节点确认 | `tailscale status` | ✅ `100.89.86.47 devbox-3 offline`（证实用户访问的 IP 已离线） |
| 网关 400 复现 | `curl http://127.0.0.1:8080/` | ✅ 400 `Client sent an HTTP request to an HTTPS server.`（root cause） |
| HTTPS 对照 | `curl -k https://127.0.0.1:8080/` | ✅ 302（证明 Caddy 只收 HTTPS） |
| 修复单测 | `node tests/portal-core.test.js` | ✅ 41/41（含 5 条协议 case） |
| 修复后端到端 | 新 portal（https 模式）登录后访问子路径 | ✅ **400 全消失**；DSH/Magpie 返回带真实 token/key 的业务 302 |

> 沙箱验证节点 `devbox-sandbox-verify` 已在验证后执行 `tailscale down` 并停止 `tailscaled`，未污染用户 tailnet。
> 注：userspace-networking 模式下，容器内 `curl http://<自己100.x>:8080` 会超时（netstack 回环限制），
> 需用 tailnet 内**另一设备**访问才是有效验收；`tailscale ping` 已证明 netstack 通。

## 5. 落地清单

- [ ] 真机 `solutions/devbox/.env` 设 `ENABLE_TAILSCALE=1`，`docker compose up -d` 重建实例。
- [ ] `tailscale status --json` 确认 `BackendState=Running` 且拿到新 100.x。
- [ ] 真机（已在 tailnet）访问 `http://<新100.x>:8080/` 及首页各服务标签，6/6 通过。
- [ ] 用修复后的 portal 代码重启/重新发布应用，确认启动日志含 `upstream … (https)`，复验子路径无 400。
- [ ] 验收后轮换 `values.yaml` 中明文凭证（GH_TOKEN / tailscale.apiKey / authKey / session.secret）。

## 6. 关联

- 指南：`../guides/tailscale-access.md`（GD-004）、`../guides/troubleshooting.md`
- 平台支持说明：`20261206-workbuddy域名-网关回源400-平台支持说明.md`
- 全局诊断报告：`/workspace/访问故障诊断报告.md`（本地留存，不入库）
