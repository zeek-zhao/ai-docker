# 变更记录 · deploy/workbuddy

> 分支：`deploy/workbuddy`（基于 `ai-devbox`）
> 规则：**每次变动都先写进本文件，再提交**。条目按时间倒序，最新在最上。
> 关联设计/方案见同目录 `README.md`、`docs/文件浏览器挂载方案.md`、`docs/VPN-Xray集成说明.md`。

---

## 2026-12-02 · VPN(Xray) 集成 devbox 镜像 + 时间戳 tag 轮转 + 导航页精简

**背景**：用户提供 `zeek-zhao/ai-server` 的 `deploy/workbuddy-subdomain` 分支作参考，要求把其 VPN(Xray VLESS-XHTTP) 实现集成进 devbox 镜像、优化镜像大小、构建 `workbuddy` tag 镜像（时间戳 tag 保留 3 次、latest 指向最新）、VPN 卡片移入「在线服务」、删除「待接入」区，并完整部署验证。

### 变更内容

| # | 文件 | 变动 |
|---|------|------|
| 1 | `docker/Dockerfile` | **新增增量镜像**：`FROM ghcr.io/zeek-zhao/devbox:latest` + 多阶段从 `ghcr.io/xtls/xray-core:latest` COPY 静态 Xray 二进制，仅 +67MB（不重建 4.88GB 工具链），ENTRYPOINT 指向 VPN 封装脚本。 |
| 2 | `docker/xray/config.json` | **新增 VLESS-XHTTP 配置**：UUID `447097c3-…`、path `/vless`、端口 10000；routing 用内联私网 CIDR 替代 `geoip:private`（精简镜像无 geoip.dat，避免配置校验失败）。 |
| 3 | `docker/caddy/Caddyfile` | **新增覆盖版**：`/vless` 与 `/vless/*` 反代 `127.0.0.1:10000`，置于 `forward_auth` 之前（VPN 客户端无网页会话 cookie）；`@dsh_xhr` 排除路径加 `/vless*`。 |
| 4 | `docker/entrypoint-vpn.sh` | **新增入口封装**：env（VLESS_UUID/PATH/PORT）渲染配置 → `xray -test` 校验 → 后台启动 → 写 `status.json` → exec 原 entrypoint。 |
| 5 | `scripts/build-workbuddy.sh` | **新增构建脚本**：时间戳 tag `YYYYMMDD-HHMM` + `latest`，保留最近 3 个时间戳 tag，清单写 `/run/devbox/workbuddy-builds.log`。已验证轮转逻辑。 |
| 6 | `scripts/start-devbox.sh` | 默认镜像改为 `workbuddy:latest`（可用 `DEVBOX_IMAGE` 回退）；docker run 增加 `ENABLE_VPN` / `VLESS_*` 环境变量。 |
| 7 | `portal/index.html` | VPN 卡片（`/vpn`）移入「AI DevBox · 在线服务」；删除整个「快捷入口·待接入」section 及渲染逻辑与占位标签样式。现 7 张卡片全部在线。 |
| 8 | `portal/vpn.html` | **新增 VPN 说明页**：连接参数、Clash Verge 配置片段（一键复制）、客户端导入步骤；占位符由服务端动态注入。 |
| 9 | `portal/server.js` | 新增 `/vpn` 页与 `/vpn/api/status` 路由；读取容器 `status.json` 动态注入 UUID/path/运行状态。 |
| 10 | `docs/VPN-Xray集成说明.md` | **新增**：架构、目录、体积优化理由、构建/tag 策略、验证记录、客户端接入。 |

### 验证结果（公网域名实测）

- 镜像：`workbuddy:20261202-1711` + `workbuddy:latest`（sha256:918ab0b…），4.95GB（+67MB）。
- tag 轮转：模拟 5 个时间戳 tag，执行后仅保留 3 个最新，`latest` 独立指向最新。
- Caddy `caddy validate` = Valid；Xray `-test` = Configuration OK。
- 容器重启后：Xray 进程运行、监听 `*:10000`；`status.json` running:true。
- 网关：`/login` 200、`/term/` 302、`/file-share/` 302（原服务不受影响）；`/vless/` 经 Caddy 返回 400，与直连 Xray 响应一致（含 `X-Padding` 头），证明 forward_auth 已绕过、协议栈正常。
- 门户：`/vpn` 页无占位符残留、状态「服务运行中」；`/vless/` 经门户透传 400。

### 安全提示
- UUID 为联调默认值，长期公网使用请用 `VLESS_UUID` 注入随机 UUID 后重建。

---

## 2026-12-02 · 快捷入口实现 + 终端/面板故障修复 + 容器监控

**背景**：用户要求把「容器监控 / 文件浏览器 / Shell」三个快捷入口从占位接成真实服务；修复 `/term/` 进不去、`magpie` 进不去；给出文件浏览器挂载方案；所有变动写文档并提交。

### 变更内容

| # | 文件 | 变动 |
|---|------|------|
| 1 | `portal/server.js` | **修复 `/term/` 终端**：`proxyUpgrade` 原手写 101 响应漏传上游 `Sec-WebSocket-Accept`，浏览器 WebSocket 校验失败导致终端连不上。改为原样透传上游 101 全部响应头。已实测经 portal 与直连网关握手头一致。 |
| 2 | `portal/server.js` | **修复 `magpie` 进不去**：magpie key 校验成功后返回 `303 Location: /`，同域门户下浏览器被带回导航首页。新增 `rewriteLocation()`，当请求路径以 `/magpie` 开头且重定向目标为裸 `/` 时改写为 `/magpie/`。实测返回 `location: /magpie/`。 |
| 3 | `portal/server.js` | **新增容器监控 API**：`/monitor/api/stats`（`docker stats --no-stream` + `docker ps` 元数据 + `df`，2 秒缓存）、`/monitor/api/health`。 |
| 4 | `portal/monitor.html` | **新增容器监控页**：`/monitor`，深色风格，每 3 秒刷新，展示容器数/CPU/内存/PID 汇总表 + 磁盘占用，同域复用分享链接鉴权。 |
| 5 | `portal/index.html` | **接上 3 个快捷入口**：容器监控 → `/monitor`、文件浏览器 → `/file-share/`、Shell 网站 → `/term/`；VPN 代理保持「待接入」占位（真实地址待用户提供）。 |
| 6 | `docs/文件浏览器挂载方案.md` | **新增**：现状梳理 + 方案 A（数据目录放内容，推荐）/ B（宿主只读挂载 `:ro`）/ C（挂载点聚合）+ 权限/安全约束 + 快速命令。 |
| 7 | `CHANGELOG.md` | **新增**：本变更记录文件。 |

### 验证结果

- `/monitor/api/stats` → HTTP 200，返回 `workbuddy-devbox` 实时 CPU 0.34% / 内存 1.24GiB(1.01%) / PID 131 / 磁盘 3% 等。
- `/monitor` → HTTP 200，7322 字节。
- `/term/ws` 带 `devbox_auth` cookie → HTTP 101，`sec-websocket-accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=`（与直连网关一致）。
- `/magpie/?k=<key>` → HTTP 303 `location: /magpie/` + `set-cookie: magpie_web_3430=...`。
- 导航页 3 张快捷卡片 `path` 均为真实地址。

### 登录提示
DevBox 服务首次登录：`dev` / `Devbox@20260726`（root：`Root@20260726`）。分享链接 sharecode 必须保留。

---

## 2026-12-02 · 导航页接入 DevBox 全部服务并公网反代发布（commit `ee655a7`）

**背景**：用户要求把 AI DevBox 里的服务全部放进导航页并公网可访问。

- 导航页改为 6 张 DevBox 在线卡片（控制台 / Web 终端 / 文件共享 / DSH / Magpie / 网关登录）+ 4 张快捷入口占位。
- 发布形态从「纯静态页」升级为 **Node 反向代理应用**：`/` 返回导航页，其余路径同域透传到 DevBox 网关 `127.0.0.1:8080`，支持 WebSocket。
- 修复 DSH/Magpie 401：把公网域名加入 `DEVBOX_EXTRA_TRUSTED_HOSTS`，`PUBLIC_URL/DSH_PUBLIC_URL/MAGPIE_WEB_URL` 指向公网域名；DSH token / Magpie key 由服务端实时读取注入页面（`__DSH_TOKEN__` / `__MG_KEY__`），避免容器重启后链接失效。
- 全部改动提交推送到 `deploy/workbuddy`；devbox 由 supervisor 保持自启动。

---

## 2026-12-02 · 将 ai-devbox 封装为 supervisord 自启动服务（commit `7e8c57b`）

**背景**：用户要求基于 `ai-devbox` 建 `deploy/workbuddy` 分支，拉取 devbox Docker 并封装进发布服务，托管到沙箱 supervisord。

- 克隆 `zeek-zhao/ai-docker`，基于 `ai-devbox` 新建 `deploy/workbuddy`，用 `zeek.zhao / zeek.zhao@foxmail.com` 身份提交并推送。
- 拉取 `ghcr.io/zeek-zhao/devbox:latest`。
- 新增 `scripts/start-devbox.sh`：等 dockerd 就绪 → 校验/拉镜像 → 清理残留 → 前台运行容器；映射 Web `8080`、SSH `2222`，数据挂 `solutions/devbox/data`。
- 新增 `supervisor/devbox.conf`，安装到 `/usr/local/share/supervisor/`（主配置 `[include]` 已含该目录），program `workbuddy-devbox` 开机自启。
- 新增 `README.md` 记录部署说明。
- 凭据（TOKEN）全程走环境变量注入，不落盘、不进提交历史。

---

## 凭据与敏感信息处理约定

- GitHub TOKEN、分享码 sharecode 等仅用于本地操作，**不写入仓库任何文件**。
- 脚本中默认口令（`Devbox@20260726` / `Root@20260726`）仅供联调，长期/公网使用须以环境变量 `DEV_PASSWORD` / `ROOT_PASSWORD` 注入强口令后更新线上。
