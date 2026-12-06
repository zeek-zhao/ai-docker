#!/usr/bin/env bash
# DevBox Bats 测试入口（BTS-001 / v8 R3）：把用例拷进容器执行（bats 为镜像内置，位于 nvm node bin）
# 用法：./tests/run-tests.sh [容器名] [用例...]
#   不带用例：默认跑 smoke.bats + vpn.bats（全量，对应终验 V1~V5）
#   指定用例：./tests/run-tests.sh devbox vpn.bats   # 只跑 VPN 专项
# 环境变量：WEB_PORT（缺省 8080）、SMOKE_HOST、DEVBOX_BURL、VPN_EXIT_IP（VP4 可选）
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
C="${1:-devbox}"; shift || true
PORT=${WEB_PORT:-8080}
command -v docker >/dev/null || { echo "需要 docker"; exit 1; }
docker ps --format '{{.Names}}' | grep -qx "$C" || { echo "容器 $C 未运行"; exit 1; }

# 待执行用例（默认 smoke + vpn + ts-lan）
CASES=("$@")
if [ "${#CASES[@]}" -eq 0 ]; then CASES=(smoke.bats vpn.bats ts-lan.bats mounts.bats); fi
for f in "${CASES[@]}"; do
  [ -f "$HERE/$f" ] || { echo "用例不存在: $HERE/$f"; exit 1; }
done

# /tests 可能残留为同名文件（早期误拷），先清理再建目录
docker exec "$C" sh -c 'rm -rf /tests && mkdir -p /tests'
for f in "${CASES[@]}"; do docker cp "$HERE/$f" "$C:/tests/$f"; done

# bats 在 nvm node bin 下，exec 非登录 shell 需显式补 PATH
docker exec "$C" sh -c 'export PATH="$(ls -d /opt/nvm/versions/node/*/bin | head -1)":$PATH; export SMOKE_HOST="${SMOKE_HOST:-127.0.0.1}" SMOKE_WEB_PORT='"$PORT"' DEVBOX_BURL="${DEVBOX_BURL:-}" VPN_EXIT_IP="${VPN_EXIT_IP:-}"; bats --tap '"$(printf '%s ' "${CASES[@]/#//tests/}")"
