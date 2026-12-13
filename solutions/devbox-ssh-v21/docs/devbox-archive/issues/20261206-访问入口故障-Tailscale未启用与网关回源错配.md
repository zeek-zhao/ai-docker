# 20261206 访问入口故障：Tailscale 未启用 + 域名子路径 400（含发布实测与次生问题）

> 编号：R35（登记于 `../03-风险登记.md`） · 日期：2026-12-06 · 维护人：zeek.zhao
> 镜像：`ghcr.io/zeek-zhao/devbox:latest` revision `67c288d` · 验证容器：`devbox-v13`
> 性质：**①Tailscale 为部署配置；③域名 400 为本仓库代码 bug（已修复）；②裸域名 403 为网关 L1 正常行为**。
> 容器内部服务本身正常——发布实测后首页/终端/DSH/Magpie 浏览器端全部 200。

## 1. 现象

用户反馈三个入口异常，以及修复过程中的最终实测结论：

| 入口 | 用户现象 | 最终实测结论 | 层面 |
|---|---|---|---|
| 局域网 `https://127.0.0.1:8080` | 可用 | 6/6 服务正常（首页/终端/文件/系统/DSH/Magpie） | ✅ 容器正常 |
| workbuddy 域名（裸域名） | 打不开 | **403「链接不完整」**（网关 L1 鉴权） | 正常行为，需完整 sharecode 链接 |
| workbuddy 域名（带 sharecode 登录后） | 首页能开、服务打不开 | 修复前子路径全 400；**修复并发布后浏览器实测全部 200** | 本仓库代码 bug，已修 |
| Tailscale IP `100.89.86.47:8080` | 打不开 | tailnet 显示 `devbox-3 offline`；新容器 `ENABLE_TAILSCALE=0` | 部署配置，沙箱已启用新节点 `100.94.235.54` |

## 2. 根因

### 2.1 Tailscale 100.x 不通（部署配置，已在沙箱复现并验证修复）

- 新容器 `devbox-v13` 以 `docker run` 方式启动，**未传 `ENABLE_TAILSCALE=1`**（compose 默认 `${ENABLE_TAILSCALE:-0}`），
  启动日志明确 `[entrypoint] tailscale 未启用（ENABLE_TAILSCALE=0）`，`tailscaled` 未运行，无 100.x 地址。
- tailnet 节点列表实证：`100.89.86.47 devbox-3 offline, last seen 22m ago`——用户访问的正是这个**已离线的旧节点**；
  旧实例停止后该 IP 不再指向任何在线设备。用户真机 `100.76.14.101 zeek-zhao windows` 在线，说明真机已在同一 tailnet，访问端无问题。
- **关键**：无线上解锁依赖——`values.yaml` 的 auth key 有效，沙箱实测可用（见 §4）。

### 2.2 workbuddy 域名服务 400（portal 反代协议错配，本仓库已修复）

浏览器与 curl 双重复现的链路：

```
GET /?sharecode=<码>          → 302 /login（网关放行，portal 要求登录）
POST /login                   → 302 /，下发 wb_auth + __wb_rsc cookie
GET /                         → 200（首页导航正常）
GET /term/ /dsh/ /magpie/ /file-share/ /sys-share/ /_auth/status
                              → 400  "Client sent an HTTP request to an HTTPS server."
                                     Server: CloudStudio Gateway
```

- **根因**：`portal/server.js` 原用 `http.request()` 明文反代到 DevBox Caddy:8080，
  而 Caddy 在 `ENABLE_TLS=1`（默认）时对该端口启用自签 TLS、只收 HTTPS，
  明文 HTTP 命中即回 `Client sent an HTTP request to an HTTPS server.`；400 经 portal/网关透传给用户。
  `Server: CloudStudio Gateway` 只是网关透传上游错误时保留的头，**不代表错误由网关产生**。
  初版曾误判为「平台网关回源错配、平台侧无法修」，二次深挖推翻——根因在本仓库代码，已修复。
- 反证：`curl http://127.0.0.1:8080/` 复现 400，而 `curl -k https://127.0.0.1:8080/` 正常（302）；
  首页因由 portal 直接返回 HTML、不触发反代，故能开。
- 首页卡片 `path`（`/term/` `/dsh/` `/magpie/`）为相对路径，写法正确，非卡片链接问题。
- 裸域名 403「链接不完整」由网关 L1 鉴权返回，必须带完整 `?sharecode=` 链接。

## 3. 修复

### 3.1 Tailscale：真机启用补丁（本仓库可交付，见 §6 落地清单）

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
若平台方询问，用 `网关回源400-平台支持说明.md` §6 口径答复——**无需平台介入**。

## 4. 验证（沙箱实测，第一轮：根因与修复）

| 验证项 | 方法 | 结果 |
|---|---|---|
| auth key 有效性 | 容器内 `tailscaled --tun=userspace-networking` + `tailscale up --authkey=<values.yaml 值>` | ✅ `up` 退出码 0 |
| 上线状态 | `tailscale status --json` | ✅ `BackendState=Running`，`Self.TailscaleIPs=[100.94.235.54, fd7a:…]` |
| tailnet 连通 | `tailscale ping 100.76.14.101`（用户真机） | ✅ `pong … via DERP(sin)`（多次 354ms~1s） |
| 服务入口可达 | `ss -tlnp \| grep :8080` | ✅ Caddy 监听 `*:8080`，100.x 流量可达 |
| 旧节点确认 | `tailscale status` | ✅ `100.89.86.47 devbox-3 offline`（证实用户访问的 IP 已离线） |
| 网关 400 复现 | `curl http://127.0.0.1:8080/` | ✅ 400 `Client sent an HTTP request to an HTTPS server.`（root cause） |
| HTTPS 对照 | `curl -k https://127.0.0.1:8080/` | ✅ 302（证明 Caddy 只收 HTTPS） |
| 修复单测 | `node tests/portal-core.test.js` | ✅ 41/41（含 5 条协议 case），location/subscription 回归 11/11 + 5/5 |
| 修复后端到端 | 新 portal（https 模式）登录后访问子路径 | ✅ **400 全消失**；DSH/Magpie 返回带真实 token/key 的业务 302 |

> 注：userspace-networking 模式下，容器内 `curl http://<自己100.x>:8080` 会超时（netstack 回环限制），
> 需用 tailnet 内**另一设备**访问才是有效验收；`tailscale ping` 已证明 netstack 通。

## 5. 发布后实测与次生问题排查（第二轮，2026-12-06 晚）

第一轮修复提交后，用户要求「用修复后代码重启/重新发布并浏览器实测」，遂有本轮。

### 5.1 发布动作

- 旧 3000 端口 portal 进程是手动 `node server.js` 启动（zsh history 可查），未被 PM2/supervisor 托管；
  **发布 = kill 旧进程 → 用工作区新代码按原参数重启**。
- 重启后启动日志确认 `upstream 127.0.0.1:8080 (https)`——协议感知修复已生效。
- 清理过程中有两处副作用均已恢复：一次 `pkill -f` 误伤当前 shell；一次启动 cwd 写错（应在 `portal/` 目录）导致 3000 短暂无服务，
  随即用正确 cwd 重启恢复。诊断代码（`AUTH_DEBUG`）在验证后已从 `server.js` 还原，工作区无残留。

### 5.2 浏览器实测结果（公网域名，登录态）

浏览器 MCP 工具在当前环境未暴露，采用 **Playwright + Chromium** 等效实测（截图为真实页面）：

| 服务 | 结果 | 页面特征 |
|---|---|---|
| 首页 | ✅ 200 | 运维导航中心 |
| Web 终端 | ✅ 200 | 真实 tmux + zsh 提示符 `dev@… zsh -l` |
| DSH | ✅ 200 | 真实 DS Bot 面板 |
| Magpie | ✅ 200 | 真实 magpie 面板 |
| 文件共享 / 系统视图 | ✅ 200 | filebrowser 自身登录页（独立鉴权，非 portal 登录页，属正常） |

**400 与 502 计数均为 0**。截图留存：`/workspace/ai-docker-v13-browser/screenshots/final-0{1,3,6,7}-*.png`。

### 5.3 次生问题：400 修复后服务跳回登录页

**现象**：首轮浏览器测试中，400 全消失，但登录后访问各服务都被踢回 `/login?next=…`。

**排查过程（关键分步）**：

1. curl 显式带 `wb_auth` + `__wb_rsc` 复现：只带 `wb_auth` → 403（网关 L1 要求 `__wb_rsc`）；带全 → DSH/Magpie 业务 302 正常（带真实 token/key），
   但 `/term/`、`/file-share/` 仍 302 到 login。
2. 排除测试脚本自身 bug：shell 变量跨工具调用丢失导致 Cookie 头为空；grep 取值已含 `wb_auth=` 前缀又拼一次；
   `Secure` cookie 在 `http://127.0.0.1` 下不被 curl/Chromium 保存（线上 HTTPS 无此问题）。
3. **决定性诊断**：临时给 `isAuthed()` 注入 `AUTH_DEBUG=1` 日志，发现 `/term/` 的 `authed=true`（portal 守卫已通过），
   但响应仍是 302——**证明该 302 不是 portal 守卫产生，而是反代到 Caddy:8080 后由 Caddy 的 `forward_auth` 返回**。
4. 检查登录响应 Set-Cookie：只有 `wb_auth`，**没有 `devbox_auth`** → `silentDevboxLogin()` 没有成功取得 devbox 会话。
5. 根因：`devbox-v13` 容器内 dev 用户密码是**启动时随机生成**并写入 `/var/lib/devbox/dev-password`，
   与 portal `credentials.json` 中配置的固定密码不一致 → `silentDevboxLogin()` 用旧密码 POST Caddy `/login` 失败 →
   无 `devbox_auth` → Caddy `forward_auth` 把服务路径 302 到 login。
   这是**次生问题**：400 修复前被更早的 400 挡住而未显现，且属**部署配置漂移**，非代码 bug。

**解决办法（沙箱已验证）**：

- 将 `/var/lib/devbox/dev-password` 对齐为 `credentials.json` 中的固定密码；
- 以完整环境重启 auth-gate（`AUTH_USER` / `AUTH_PASSWORD` / `LISTEN_ADDR=127.0.0.1:9090` /
  `SESSION_TTL_HOURS=168` / `COOKIE_SECRET`），使其重读密码与 cookie secret；
- 验证 `POST https://127.0.0.1:8080/login` 恢复下发 `devbox_auth`（302 + Set-Cookie）；
- 用干净代码（已移除诊断日志）重启 portal，重新登录 → 浏览器实测各服务全部 200。

> **真机必查**：正式部署必须用 `.env` 的 `DEV_PASSWORD` 固定密码，与 `portal/credentials.json` 保持一致，
> 否则同样会「首页能开、服务跳登录页」。这是部署配置一致性问题，不是代码缺陷。

### 5.4 Tailscale 恢复并保持在线

- 重新 `tailscaled --tun=userspace-networking` + `tailscale up --authkey=<values.yaml 值> --hostname=devbox-v13`；
- 状态：`BackendState=Running`，`TailscaleIPs=[100.94.235.54, …]`，`ping 100.76.14.101`（用户真机）通；
- 本轮**保持运行不再 down**（第一轮验证后曾 down 清理）。用户访问的 `100.89.86.47` 仍是离线旧节点 `devbox-3`，
  新入口请用 **`100.94.235.54`**（以真机 `tailscale ip -4` 实得为准）。

### 5.5 环境限制（如实记录）

- 浏览器 MCP 工具未在当前环境暴露，全部浏览器验证用 Playwright + Chromium 完成。
- **Tailscale IP 入口无法在沙箱侧用浏览器验证**：沙箱宿主不在 tailnet，容器内访问自身 100.x 受 netstack 回环限制。
  服务端已在线、ping 真机通、Caddy 监听 8080，需真机浏览器打开 `https://100.94.235.54:8080/` 做最终确认。

## 6. 落地清单

- [ ] 真机 `solutions/devbox/.env` 设 `ENABLE_TAILSCALE=1`，`docker compose up -d` 重建实例。
- [ ] `tailscale status --json` 确认 `BackendState=Running` 且拿到新 100.x；真机访问 `http://<新100.x>:8080/`。
- [ ] 用修复后的 portal 代码重启/重新发布应用，确认启动日志含 `upstream … (https)`，复验子路径无 400。
- [ ] **确认 `.env` 的 `DEV_PASSWORD` 与 `portal/credentials.json` 密码一致**，避免「首页能开、服务跳登录页」。
- [ ] 验收后轮换 `values.yaml` 中明文凭证（GH_TOKEN / tailscale.apiKey / authKey / session.secret）。

## 7. 关联

- 指南：`../guides/tailscale-access.md`（GD-004）、`../guides/troubleshooting.md`
- 平台支持说明：`../../../../develop/devbox/workbuddy/docs/网关回源400-平台支持说明.md`
- 全局诊断报告：`/workspace/访问故障诊断报告.md`（本地留存，不入库）
