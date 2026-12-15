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

# 待执行用例（默认 smoke + vpn；ts-lan.bats 已迁 devbox-gw/tests/——GAP-02，2026-12-15 TS-04 同批，
# 迁移原委见 solutions/devbox-gw/tests/ts-lan.bats 头注记；本容器矩阵不再默认执行该件）
CASES=("$@")
if [ "${#CASES[@]}" -eq 0 ]; then CASES=(smoke.bats vpn.bats mounts.bats entry-matrix.bats gw.bats dsh.bats policy.bats v13-seeding-watermark.bats v17-dsh-bridge.bats); fi
for f in "${CASES[@]}"; do
  [ -f "$HERE/$f" ] || { echo "用例不存在: $HERE/$f"; exit 1; }
done

# v17 P4：测试预检——root 侧 dsh CLI/启动期写入会在 ~/.dsh 留 root 属主文件，
# 使 DS2（档案属主全 dev）误报；测试前统一回收（自愈，不改被测逻辑）
docker exec "$C" bash -c "command -v chown >/dev/null && chown -R ${DEV_USER:-dev}:${DEV_USER:-dev} /home/${DEV_USER:-dev}/.dsh/" 2>/dev/null || true
# /tests 可能残留为同名文件（早期误拷），先清理再建目录
docker exec "$C" sh -c 'rm -rf /tests && mkdir -p /tests'
for f in "${CASES[@]}"; do docker cp "$HERE/$f" "$C:/tests/$f"; done
# v20 D2：MG 面板升级用例与 magpie-panel-update.mjs 已随内嵌 magpie 移除（面板运维归 magpie-gw 栈）

# bats 在 nvm node bin 下，exec 非登录 shell 需显式补 PATH
# v9 修复：docker exec 默认不透传宿主环境变量，原写法 DEVBOX_BURL/VPN_EXIT_IP/RUN_SKIP_CASES
# 在容器内永远为空（smoke 的 https 默认 BASE 对 http 容器全挂、真机开关失效）。改 -e 显式透传。
# -e WEB_PORT：容器内 bats 读 PORT="${WEB_PORT:-8080}"，避免宿主发布端口(8000)污染
docker exec \
  -e SMOKE_HOST="${SMOKE_HOST:-127.0.0.1}" \
  -e SMOKE_WEB_PORT="$PORT" \
  -e WEB_PORT="$PORT" \
  -e DEVBOX_BURL="${DEVBOX_BURL:-}" \
  -e VPN_EXIT_IP="${VPN_EXIT_IP:-}" \
  -e RUN_SKIP_CASES="${RUN_SKIP_CASES:-0}" \
  -e LAN_PING_HOST="${LAN_PING_HOST:-}" \
  -e TS_PEER_100X="${TS_PEER_100X:-}" \
  -e TS_PEER_BURL="${TS_PEER_BURL:-}" \
  -e WB_LAN_IP="${WB_LAN_IP:-}" \
  -e WB_TS_IP="${WB_TS_IP:-}" \
  "$C" sh -c 'export PATH="$(ls -d /opt/nvm/versions/node/*/bin | head -1)":$PATH; export SMOKE_HOST="${SMOKE_HOST:-127.0.0.1}" SMOKE_WEB_PORT='"$PORT"'; bats --tap '"$(printf '%s ' "${CASES[@]/#//tests/}")"
