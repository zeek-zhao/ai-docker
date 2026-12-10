#!/usr/bin/env bash
# =============================================================================
# start-portal.sh —— WorkBuddy 门户可移植启动封装（v8 沿用 v7）
# 用途：把 portal/server.js 的启动从"发布平台私有约定"抽成标准入口，供
#       systemd(portal.service) / supervisor(portal.conf) / 直接执行 三种方式复用。
# 原则：只做 env 装配与 exec，不改 portal 逻辑；凭证来自 credentials.json / 环境变量，
#       本脚本不含任何明文口令（v8 R1/H1）。
# 用法：
#   ./scripts/start-portal.sh              # 前台运行（supervisor/systemd 用）
#   PORT=3000 PUBLIC_HOST=xxx ./scripts/start-portal.sh
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PORTAL_DIR="$(cd "$HERE/../portal" && pwd)"

# v9 P2（Q6 拍板）：ENABLE_PORTAL_AUTH 真正生效——0 表示该场景不部署 portal L2 层
# （local 场景口径：不起门户，容器内 auth-gate L3 统一登录仍保留）。1/未设则正常启动。
if [ "${ENABLE_PORTAL_AUTH:-1}" = "0" ]; then
  echo "[start-portal] ENABLE_PORTAL_AUTH=0：按场景口径不启动门户层（local 不部署 portal，L2 关闭）" >&2
  exit 0
fi

# 可选：加载 portal/.env（若存在），不覆盖显式环境变量
if [ -f "$PORTAL_DIR/.env" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|\#*) continue ;; esac
    key="${line%%=*}"; val="${line#*=}"
    case "$key" in *[!A-Za-z0-9_]*) continue ;; esac
    val="${val%\"}"; val="${val#\"}"
    [ -z "${!key+x}" ] && export "$key=$val"
  done < "$PORTAL_DIR/.env"
fi

NODE_BIN="${NODE_BIN:-$(command -v node || true)}"
if [ -z "$NODE_BIN" ] && [ -d /opt/nvm/versions/node ]; then
  NODE_BIN="$(ls -d /opt/nvm/versions/node/*/bin/node 2>/dev/null | head -1)"
fi
[ -n "$NODE_BIN" ] && [ -x "$NODE_BIN" ] || { echo "[start-portal] 未找到 node" >&2; exit 1; }

cd "$PORTAL_DIR"
echo "[start-portal] 启动门户：PORT=${PORT:-3000} PUBLIC_HOST=${PUBLIC_HOST:-（未设）} node=$(basename "$NODE_BIN")"
exec "$NODE_BIN" server.js
