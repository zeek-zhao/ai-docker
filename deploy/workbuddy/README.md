# deploy/workbuddy —— DevBox 沙箱托管部署

> 分支：`deploy/workbuddy`（基于 `ai-devbox` 切出）
> 用途：把 ai-devbox 的 Docker 镜像拉取并封装进 WorkBuddy 沙箱，
> 由 supervisord 随容器自启动，供导航页卡片跳转访问。

## 1. 组成

| 文件 | 作用 |
|---|---|
| `scripts/start-devbox.sh` | 等 dockerd 就绪 → 校验/拉取镜像 → 清理残留 → 前台运行 devbox 容器 |
| `supervisor/devbox.conf` | supervisor `[program:workbuddy-devbox]`，容器启动时自动拉起 |
| `README.md` | 本说明 |

## 2. 安装（一次性）

主 supervisord.conf 的 `[include]` 已包含 `/usr/local/share/supervisor/*.conf`：
```
[include]
files = ... /usr/local/share/supervisor/*.conf
```

因此把配置软链/拷贝到该目录即可随容器自启：
```bash
mkdir -p /usr/local/share/supervisor
cp deploy/workbuddy/supervisor/devbox.conf /usr/local/share/supervisor/devbox.conf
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
- 默认账号：`dev` / `Devbox@20260726`，`root` / `Root@20260726`
  （可用环境变量 `DEV_PASSWORD` / `ROOT_PASSWORD` 覆盖）

发布命令：
```bash
node <skill>/scripts/publish.js --dir /workspace/ai-docker/deploy/workbuddy/portal --language node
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

- 口令以默认值写入启动脚本，仅用于联调；公网/共享环境请通过环境变量注入强口令。
- `.env`、`*.key`、`secrets/key.txt` 均被 `.gitignore` 排除，不入库。
