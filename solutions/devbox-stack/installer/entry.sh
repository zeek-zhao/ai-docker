#!/usr/bin/env bash
# entry.sh —— devbox-stack kit 入口（config 阶段① / deploy 阶段② 分发）
set -euo pipefail
case "${1:-}" in
  config) exec /kit/installer/config.sh config ;;
  deploy) exec /kit/installer/deploy.sh deploy ;;
  ""|help|-h|--help)
    cat <<'EOF'
devbox-stack kit（IMG-LAYER-002 · E2-A3）
  阶段① 配置：docker run --rm -v <目标目录>:/stack/work -v <values目录>:/stack/values:ro \
              ghcr.io/zeek-zhao/devbox-stack:kit config
  阶段② 部署：docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
              -v <目标目录>:/stack/work \
              ghcr.io/zeek-zhao/devbox-stack:kit deploy
  Stack 页：  http://<宿主IP>:8090/（deploy 成功后自动起）
EOF
    ;;
  *) echo "[FATAL] 未知命令：$1（config|deploy）" >&2; exit 2 ;;
esac
