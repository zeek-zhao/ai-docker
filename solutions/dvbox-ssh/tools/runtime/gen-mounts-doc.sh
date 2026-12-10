#!/usr/bin/env bash
# =============================================================================
# gen-mounts-doc.sh —— 从运行中的容器实时生成挂载映射文档（v6.5，防文档漂移）
# 用法：gen-mounts-doc.sh > docs/mounts.md
# bats 用例 RF-MOUNT-DOC 会比对文档表与 docker inspect 实况是否一致。
# =============================================================================
set -euo pipefail
for ct in devbox-ssh; do
  echo "## 容器 $ct"
  echo
  echo "| host 源 | 容器路径 | 模式 |"
  echo "|---|---|---|"
  docker inspect "$ct" --format '{{range .Mounts}}{{if eq .Type "bind"}}{{.Source}} | {{.Destination}} | {{.Mode}}{{"\n"}}{{else}}{{.Name}} (volume) | {{.Destination}} | rw{{"\n"}}{{end}}{{end}}' | sed 's/^/| /; s/ | / | /g; s/$/ |/'
  echo
done
cat <<'EOF'
## 服务端口映射

| 服务 | 监听 | 反代入口 |
|---|---|---|
| portal(auth-gate) | 127.0.0.1:9090 | `/` `/sso-*` |
| caddy 汇聚 | :8000 | `http://<宿主IP>:8000/<path>` |
| ttyd 终端 | 127.0.0.1:7681 | `/term/*` |
| filebrowser | 127.0.0.1:8081，root=/home/dev/files | `/file-share/*`（媒体见 `/home/dev/files/media`） |
| sys-share | 127.0.0.1:8082 | `/sys-share/*` |
| vless/xray | 10000/10001 | `/vless*` `/vws*` `/v1/*`(xapi) |
| homepage | 127.0.0.1:3000 | portal 菜单 |

## 关键挂载说明
- `data`：宿主共享目录（filebrowser 根与工作区聚合视图）；统一 uid/gid=1000（dev）运行。
- `data/media`：媒体目录，挂到 `/home/dev/files/media`（filebrowser 根内，浏览器直接可见）。
EOF
