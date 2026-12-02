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

## 3. 访问

- 镜像：`ghcr.io/zeek-zhao/devbox:latest`
- Web 入口（Caddy 网关 /login）：宿主机 `8080`
- SSH：宿主机 `2222`
- 沙箱预览地址：`https://c4867fc4b5bf48b8adda8007b7f26a95-8080.sg2.sandbox.cloudstudio.club`
- 默认账号：`dev` / `Devbox@20260726`，`root` / `Root@20260726`
  （可用环境变量 `DEV_PASSWORD` / `ROOT_PASSWORD` 覆盖）

导航页第 5 张卡片「AI DevBox」指向上述预览地址。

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
