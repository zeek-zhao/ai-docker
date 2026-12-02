# GD-006 Caddy 代理梳理：入口路由与出口形态

> 文档编号：GD-006 · 版本：v1.0 · 日期：2026-12-02 · 维护人：zeek.zhao
> 对应任务：TD-022/T2、O4。现状梳理，不改代理行为。

## 1. 范围

说明 DevBox 内 Caddy 对各服务的代理配置、容器出站（出口）流量形态，以及各服务的推荐访问方式。

## 2. 入口形态（单端口统一反代）

- 单容器单端口：宿主 `WEB_PORT`（默认 8080）→ Caddy `:8080`；`ENABLE_TLS=1` 时启动脚本向生成的 Caddyfile 注入自签证书对（`/var/lib/devbox/tls/`），**TLS 终结点就是 Caddy 自身、同端口**（O4 结论：`https://IP:8080`，证书 CN=devbox 需手动信任一次；自签证书 restart 间持久化）。
- 鉴权：`/_auth|/login|/logout` 免鉴权；其余路径经 `forward_auth 127.0.0.1:9090 /verify` 统一会话校验。
- 路由表（`config/caddy/Caddyfile`，后端全部只绑 127.0.0.1）：

| 前缀/匹配 | 后端 | 特殊处理 |
|---|---|---|
| `/v1/*` | 3425（Magpie 网关 API） | 免网页登录，认证交 Magpie |
| `/term/*` | 7681 ttyd | WebSocket 透传 |
| `/file-share/*` | 8081 filebrowser | — |
| `/dsh/*` | 3081 dsh web | handle_path 剥前缀；Host/Origin 同源化（D17 fence） |
| `/magpie/*` 及 `@magpie_api`（Referer 归属） | 3430 magpie 面板 | Origin/Referer 同源化（D18） |
| `@dsh_xhr`（绝对路径 + Referer=/dsh） | 3081 | M27 插件 XHR 分流 |
| 兜底 `/` | 3000 homepage | Host 改写 upstream 本址 |

## 3. 出口形态（出站流量）

- **Caddy 只做入口反代，不配置任何出口代理**。
- 容器出站 = docker 桥接网络经宿主 NAT 直连外网：DSH 模型调用、Magpie 上游、npm/GitHub 拉取、CI 拉镜像均此路径。
- Tailscale 为 userspace-networking：仅接管 tailnet（100.x / MagicDNS）流量，不影响默认出站；`ENABLE_TS_EXIT_NODE=1` 广播出口节点（默认关，需管理台 approve）后该容器可作 tailnet 出口。

## 4. 推荐访问方式

| 场景 | 入口 | 说明 |
|---|---|---|
| 局域网 | `${SCHEME}://${宿主IP}:${WEB_PORT}/…` | 配 `PUBLIC_URL` 可让 DSH/Magpie 链接精确生成 |
| Tailscale 网（主推） | `${SCHEME}://<MagicDNS名>:${WEB_PORT}/…` | 同一 Caddy，路径不变；完整即用链接见 `/run/devbox/SERVICES.md` |
| OpenAI 兼容 API | 任一入口的 `/v1/*` | 免网页登录，Magpie 自身认证 |
| SSH | `ssh -p ${SSH_PORT} dev@宿主IP`（tailnet 内 `-p 22 dev@<TS_IP>`） | 密码同网页登录 |

> Cookie 绑定访问 Host：跨入口切换时若 DSH/Magpie 401，按 tailscale-access.md §2 注释设置对应 env 或从对应入口兑换一次 token。

## 5. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-02 | 首版：入口路由/出口形态/访问方式表（TD-022/T2、O4） |
