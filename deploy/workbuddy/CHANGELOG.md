# 变更记录 · deploy/workbuddy

> 分支：`deploy/workbuddy`（基于 `ai-devbox`）
> 规则：**每次变动都先写进本文件，再提交**。条目按时间倒序，最新在最上。
> 关联设计/方案见同目录 `README.md`、`docs/文件浏览器挂载方案.md`。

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
