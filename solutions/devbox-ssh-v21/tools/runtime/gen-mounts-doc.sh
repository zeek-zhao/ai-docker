#!/usr/bin/env bash
# =============================================================================
# gen-mounts-doc.sh —— 从运行中的容器实时生成挂载映射文档（v6.5，防文档漂移）
# 用法：gen-mounts-doc.sh > docs/mounts.md
# bats 用例 RF-MOUNT-DOC 会比对文档表与 docker inspect 实况是否一致。
# =============================================================================
set -euo pipefail
for ct in devbox devbox-magpie devbox-ts; do
  echo "## 容器 $ct"
  echo
  echo "| host 源 | 容器路径 | 模式 |"
  echo "|---|---|---|"
  docker inspect "$ct" --format '{{range .Mounts}}{{if eq .Type "bind"}}{{.Source}} | {{.Destination}} | {{.Mode}}{{"\n"}}{{else}}{{.Name}} (volume) | {{.Destination}} | rw{{"\n"}}{{end}}{{end}}' | sed 's/^/| /; s/ | / | /g; s/$/ |/'
  echo
done
cat <<'EOF'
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
EOF
