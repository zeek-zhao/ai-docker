# develop/devbox/workbuddy —— DevBox 沙箱托管部署（分支 deploy/workbuddy）

> 分支：`deploy/workbuddy`（基于 `ai-devbox` 切出）
> 用途：把 ai-devbox 的 Docker 镜像拉取并封装进 WorkBuddy 沙箱，
> 由 supervisord 随容器自启动，供导航页卡片跳转访问。
>
> **⚠ 历史口径提示（v18，2026-12-08）**：本文档以下内容停留在 v9 时代（portal 守卫/ts serve 443）。
> 当前部署事实：local profile 下 workbuddy 入口已隐藏；全站 https:9999；Tailscale sidecar
> 共享 netns（ts serve 已退役）。部署唯一入口 `solutions/devbox/deploy-up.sh up -d`，
> 唯一配置源 `solutions/devbox/deploy-state.yaml`。本目录仅保留门户测试
> `tests/browser-e2e.py`（MATRIX/entry-matrix 引用）与 portal 凭证渲染外壳。

## 1. 组成

| 路径 | 作用 |
|---|---|
| `config/templates/portal/credentials.json.tpl` | 门户凭证模板权威源（清单已统一到 `solutions/devbox/config/manifest.yaml` 的 `portal-credentials` 段） |
| `scripts/render-portal-credentials.sh` | 从 `solutions/devbox/config/values.yaml` 渲染门户凭证（读统一清单 + `--only portal-credentials`） |
| `scripts/verify-credentials.py` | 渲染产物逐项比对 values.yaml，缺项/漂移即失败 |
| `scripts/backup-values.sh` | values.yaml 打包推送私有备份仓（唯一事实源的异地副本） |
| `scripts/build-workbuddy.sh` | 构建门户运行环境（依赖安装 + 静态检查） |
| `scripts/start-devbox.sh` | 等 dockerd 就绪 → 校验/拉取镜像 → 清理残留 → 前台运行 devbox 容器 |
| `supervisor/devbox.conf` | supervisor `[program:workbuddy-devbox]`，容器启动时自动拉起 |
| `portal/` | 公网门户：`server.js` + 导航/登录/监控/VPN 页面 |
| `README.md` | 本说明 |

### 1.1 部署文档（WP 系列）

| 文档 | 用途 |
|---|---|
| [`docs/从零部署指南.md`](docs/从零部署指南.md)（WP-002） | 下一个 AI/运维从空沙箱到公网可用的完整 SOP |
| [`docs/部署问题与解法.md`](docs/部署问题与解法.md)（WP-001） | 实踩问题与根因速查（端口对齐/PUBLIC_HOST/sub token 等） |

## 2. 安装（一次性）

主 supervisord.conf 的 `[include]` 已包含 `/usr/local/share/supervisor/*.conf`：
```
[include]
files = ... /usr/local/share/supervisor/*.conf
```

因此把配置软链/拷贝到该目录即可随容器自启：
```bash
mkdir -p /usr/local/share/supervisor
cp develop/devbox/workbuddy/supervisor/devbox.conf /usr/local/share/supervisor/devbox.conf
supervisord ctl -c /.PlnPyKFp4CRfFtgC1/supervisord-conf/supervisord.conf reload
```

## 3. 访问（公网门户 portal/）

`portal/` 是发布到公网的 Node 应用（发布技能发布此目录）：
- `/`、`/index.html` → 导航页，展示全部 DevBox 在线服务卡片
- `/devbox-home`、`/term/`、`/file-share/`、`/dsh/`、`/magpie/`、`/login` → 同域反向代理到 DevBox 网关 `127.0.0.1:8080`
- 支持 WebSocket 升级（ttyd / DSH 依赖）
- DSH token / Magpie key 每次容器重启会变，服务端启动时从容器内读取并注入导航页（15s 缓存）
- 发布网关对整域做 sharecode 鉴权（`__wb_rsc` cookie，Path=/），所有子路径自动复用

DevBox 配置：
- 镜像：`ghcr.io/zeek-zhao/devbox:latest`
- Web 入口（Caddy 网关 /login）：宿主机 `8080`；SSH：宿主机 `2222`
- `PUBLIC_URL` / `DSH_PUBLIC_URL` / `MAGPIE_WEB_URL` 均指向公网发布域名
- `DEVBOX_EXTRA_TRUSTED_HOSTS` 同时信任公网域名与沙箱预览域名（否则 DSH/Magpie fence 返回 401）
- 默认账号：`dev` / `root`（联调默认口令见 `start-devbox.sh`，与分享码一样视为已泄露、待 P0 解挂后统一轮换；
  生产必须用环境变量 `DEV_PASSWORD` / `ROOT_PASSWORD` 注入强口令）
- **⚠ 安全提示（W3-2）**：容器内 `dev` 用户可免密 sudo（`NOPASSWD:ALL`），等同容器 root；勿在不可信环境运行。

发布命令：
```bash
node <skill>/scripts/publish.js --dir /workspace/ai-docker/develop/devbox/workbuddy/portal --language node
```

## 4. 运维

```bash
# 查看状态
supervisord ctl -c /.PlnPyKFp4CRfFtgC1/supervisord-conf/supervisord.conf status workbuddy-devbox
# 重启
supervisord ctl -c ... restart workbuddy-devbox
# 容器日志
docker logs -f workbuddy-devbox
```

## 5. 安全说明

- 凭证唯一事实源是 `solutions/devbox/config/values.yaml`（0600，`.gitignore` 排除）；门户 `portal/credentials.json` 由渲染器生成，同样不入库。
- 异地副本走私有备份仓（`scripts/backup-values.sh`）；该仓一旦转 public 即等于全部凭证泄漏，属硬红线。
- 镜像内置的 `values.default.yaml` 不含任何凭证，可公开分发。
- 早期 age 加密体系（`secrets/key.txt`、`*.age`）已废弃，历史设计见 Git 提交 `8c86c1f` 之前的 `docs/archive/`（已从工作树移除，Git 历史可追溯）；现行链路见 `docs/配置渲染与镜像整合方案.md`。
