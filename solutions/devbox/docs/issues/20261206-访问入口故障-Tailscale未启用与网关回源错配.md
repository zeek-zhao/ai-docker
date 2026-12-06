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

- 400 响应体是 Go HTTP server 的标准报错 `Client sent an HTTP request to an HTTPS server.`，
  `Server: CloudStudio Gateway`——**发布网关把 HTTPS 请求以明文 HTTP 回源到上游导致协议错配**，请求未到达 devbox。
- 反证：同一路径在容器内直连 `127.0.0.1:8080` 全部 200；首页因由 portal 直接返回 HTML、不触发反代，故能开。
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

### 3.2 workbuddy 域名：平台侧重发（本仓库无法修）

按网关 403 页面自身指引：

1. WorkBuddy 客户端 → 头像 → 设置 → 数据管理 → 应用；
2. 右侧三个点 → **下线应用**；
3. **重新发布**，获取新的完整分享链接（新 sharecode）；
4. 用新链接访问并复验 `/term/` `/dsh/` `/magpie/`。

若重发后仍 400：把 `20261206-workbuddy域名-网关回源400-平台支持说明.md` 发给 WorkBuddy 平台支持，
指明「网关对子路径回源报 `Client sent an HTTP request to an HTTPS server`（明文 HTTP 打到 HTTPS 上游），首页路径正常」。

## 4. 验证（沙箱实测，2026-12-06）

| 验证项 | 方法 | 结果 |
|---|---|---|
| auth key 有效性 | 容器内 `tailscaled --tun=userspace-networking` + `tailscale up --authkey=<values.yaml 值>` | ✅ `up` 退出码 0 |
| 上线状态 | `tailscale status --json` | ✅ `BackendState=Running`，`Self.TailscaleIPs=[100.94.235.54, fd7a:…]`，`HostName=devbox-sandbox-verify` |
| tailnet 连通 | `tailscale ping 100.76.14.101`（用户真机） | ✅ `pong … via DERP(sin)`（多次 354ms~1s） |
| 服务入口可达 | `ss -tlnp \| grep :8080` | ✅ Caddy 监听 `*:8080`，100.x 流量可达 |
| 旧节点确认 | `tailscale status` | ✅ `100.89.86.47 devbox-3 offline`（证实用户访问的 IP 已离线） |
| 网关 400 | 浏览器 + curl 登录态访问子路径 | ✅ 稳定复现 `400 CloudStudio Gateway` |
| 容器内直连 | 登录态访问 `127.0.0.1:8080/<服务>` | ✅ 全部 200（反证镜像无故障） |

> 沙箱验证节点 `devbox-sandbox-verify` 已在验证后执行 `tailscale down` 并停止 `tailscaled`，未污染用户 tailnet。
> 注：userspace-networking 模式下，容器内 `curl http://<自己100.x>:8080` 会超时（netstack 回环限制），
> 需用 tailnet 内**另一设备**访问才是有效验收；`tailscale ping` 已证明 netstack 通。

## 5. 落地清单

- [ ] 真机 `solutions/devbox/.env` 设 `ENABLE_TAILSCALE=1`，`docker compose up -d` 重建实例。
- [ ] `tailscale status --json` 确认 `BackendState=Running` 且拿到新 100.x。
- [ ] 真机（已在 tailnet）访问 `http://<新100.x>:8080/` 及首页各服务标签，6/6 通过。
- [ ] WorkBuddy 客户端下线应用 → 重新发布 → 新链接复验子路径 200；否则提平台工单（附平台支持说明）。
- [ ] 验收后轮换 `values.yaml` 中明文凭证（GH_TOKEN / tailscale.apiKey / authKey / session.secret）。

## 6. 关联

- 指南：`../guides/tailscale-access.md`（GD-004）、`../guides/troubleshooting.md`
- 平台支持说明：`20261206-workbuddy域名-网关回源400-平台支持说明.md`
- 全局诊断报告：`/workspace/访问故障诊断报告.md`（本地留存，不入库）
