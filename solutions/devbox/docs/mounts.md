## 容器 devbox

| host 源 | 容器路径 | 模式 |
|---|---|---|
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/tools/runtime/magpie-restore.sh | /usr/local/bin/magpie-restore.sh | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/data/media | /home/dev/files/media | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/entrypoint.d | /usr/local/bin/entrypoint.d | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/tools/runtime/magpie-backup.sh | /usr/local/bin/magpie-backup.sh | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/mcp-servers | /opt/mcp-servers | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/config/vpn/Caddyfile | /opt/devbox/config/vpn/Caddyfile | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/data | /home/dev/data | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/config | /run/wb-config | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/tools/runtime/gen-services-md.sh | /usr/local/bin/gen-services-md.sh | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/tools/runtime | /usr/local/share/devbox/tools/runtime | ro |
| devbox_magpie-data (volume) | /mnt/magpie-data | rw |
|  |

## 容器 devbox-magpie

| host 源 | 容器路径 | 模式 |
|---|---|---|
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/mcp-servers | /opt/mcp-servers | ro |
| devbox_magpie-data (volume) | /data | rw |
| devbox_magpie-config (volume) | /config | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/data/.dsh | /data/.dsh | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/data | /mnt/devdata | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/magpie | /opt/magpie-glue | ro |
|  |

## 容器 devbox-ts

| host 源 | 容器路径 | 模式 |
|---|---|---|
| devbox_tailscale-state (volume) | /var/lib/tailscale | rw |
|  |

## 服务端口映射（devbox-ts 共享网络栈）

| 服务 | 监听 | 反代入口（tsipv 主 / tsipv4 补充） |
|---|---|---|
| portal(auth-gate) | 127.0.0.1:9090 | `/` `/sso-*` `/console*` |
| caddy 汇聚 | :8080 (TS ipv4) / MagicDNS 443 | `https://<ts域名>/<path>` 与 `http://<100.x>:8080/<path>` |
| dsh web | 127.0.0.1:3081 | `/dsh/*`（ENABLE_DSH=1） |
| magpie web | 127.0.0.1:3430 | `/magpie/*`（ENABLE_MAGPIE=1） |
| magpie gateway | 127.0.0.1:3425 | `/v1/*` |
| ttyd 终端 | 127.0.0.1:7681 | `/term/*` |
| filebrowser | 127.0.0.1:8081，root=/home/dev/files | `/file-share/*`（媒体见 `/home/dev/files/media`） |
| sys-share | 127.0.0.1:8082 | `/sys-share/*` |
| vless/xray | 10000/10001 | `/vless*` `/vws*` `/v1/*`(xapi) |
| homepage | 127.0.0.1:3000 | portal 菜单 |
| workbuddy console（可选） | 18900/18990 | `/console*` |

## 关键挂载说明
- `data/.dsh`：DSH home 宿主共享目录；devbox 侧 `/home/dev/.dsh` 软链至此，magpie 侧挂于 `/data/.dsh`。
  v6.5 起两容器统一以 uid/gid=1000（dev）运行，杜绝 root 属主漂移；`settings.yaml` 为 600。
- `data/media`：媒体目录，挂到 devbox `/home/dev/files/media`（filebrowser 根内，浏览器直接可见）。
- `magpie` 入口脚本：v6.5 起整目录挂载 `./magpie → /opt/magpie-glue:ro`（单文件挂载在 git 更新后会
  因 inode 更换而陈旧，曾致旧入口缺 settings.yaml 恢复逻辑）。
