#!/usr/bin/env bash
# =============================================================================
# verify.sh —— 宿主侧分服务自检薄壳（docs/16 G-02）
# 映射关系（README「部署入口与自检」节同步固化）：
#   本脚本（宿主薄壳） → docker exec <容器> /usr/local/share/devbox/tools/v21/verify
#   镜像内 tools/v21/verify 为唯一实现（Dockerfile.app 软链 /usr/local/bin/devbox-verify）；
#   tests/v21.bats 与其共享断言口径（方案 AGENTS.md「测试随镜像」）。
# 用法：bash deploy/verify.sh [caddy|auth|filebrowser|homepage|terminal|ssh|vpn|all]
#   （参数原样透传镜像内 verify；容器名默认 devbox-ssh，可用 DEVBOX_NAME 覆写）
# =============================================================================
set -euo pipefail
CN="${DEVBOX_NAME:-devbox-ssh}"
TOOL="/usr/local/share/devbox/tools/v21/verify"
docker exec "$CN" "$TOOL" "$@"
