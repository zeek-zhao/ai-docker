# develop/devbox/local —— 本地/通用机器部署外壳（v8 迭代 I1）

> 用途：在普通机器（非 WorkBuddy 公网沙箱）上，用最小外壳把 devbox 镜像跑起来，供本机/局域网访问。
> 复用 `solutions/devbox/docker-compose.yml` 的 base 编排，不引入第二套架构。

## 1. 组成

| 路径 | 作用 |
|---|---|
| `compose.local.yml` | base compose 叠加：本地场景覆盖（不起 portal、直连 8080、可关登录、无 VPN 对外） |
| `scripts/detect-env.sh` | 探测 LAN IPv4 + hostname，生成 `.env`（600，不入库） |
| `scripts/start.sh` | 等 dockerd → 拉固定 digest 镜像 → `compose up -d` |
| `scripts/stop.sh` | `compose down`（默认保留数据卷） |

## 2. 快速开始

```bash
cd develop/devbox/local
./scripts/start.sh
```

脚本会自动探测环境生成 `.env`，拉取镜像并以 `base + local` 叠加起容器。停止：`./scripts/stop.sh`。

如需固定镜像版本（生产建议锁 digest）：

```bash
DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox@sha256:<digest> ./scripts/start.sh
```

## 3. 与 workbuddy 部署的 4 项差异

| 项 | workbuddy（`develop/devbox/workbuddy/`） | local（本目录） |
|---|---|---|
| 门户层 | 部署 `portal/`（公网 Node 应用 + sharecode L1 鉴权） | 不起 portal，直连容器 Caddy |
| 访问入口 | 公网域名 + 分享码 | `http://<LAN_IP>:8080` 局域网直连 |
| 登录 | `ENABLE_PORTAL_AUTH=1`（公网门户鉴权） | `ENABLE_PORTAL_AUTH=0`，可关登录（容器 Caddy auth-gate 仍常开，如需关用容器侧开关） |
| VPN 对外 | `ENABLE_VPN=1`，对外分发订阅 | `ENABLE_VPN=0`，无对外代理/订阅 |

补充：`local` 默认 `ENABLE_TLS=0`（局域网 IP 直连走 http，避免自签证书告警；对应 `gen-homepage-yaml.sh` 的 I6 修正）；`workbuddy` 默认 `ENABLE_TLS=1`。

## 4. 特权口径

`compose.local.yml` 显式继承 base compose 的特权声明（`cap_add: SYS_ADMIN` + `seccomp/apparmor=unconfined`），供 `/sys-share` 系统只读视图的实时 bind 使用。若不接受该权限面，移除 base 中这三个 flag，entrypoint 会自动回落快照模式（见 WP-002 §2.10）。

## 5. 安全说明

- `.env` 与 `values.yaml` 均不入库（`.gitignore` 已排除）；口令由容器启动时按场景生成并持久化，脚本内无明文。
- 本外壳不挂宿主根/工作区目录，权限面小于 workbuddy 部署。
