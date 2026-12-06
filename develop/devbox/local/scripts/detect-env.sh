#!/usr/bin/env bash
# =============================================================================
# detect-env.sh —— local 部署环境探测与 .env 生成（local-N 任务，分支 local）
# 文档编号：DL-001 · 版本：v1.0 · 2026-12-07 · 维护人：zeek.zhao
# 规则（方案文档 §3.1）：
#   LOCAL_WEB_PORT 优先级：显式环境变量 > 已有 .env 的 WEB_PORT > 默认 9999
#   WEB_PORT 写出用 LOCAL_WEB_PORT，且"继承已有值"，不再强制覆盖（修 K3）
#   PUBLIC_URL = http://${LAN_IP}:${LOCAL_WEB_PORT}
#   WB_HOST_BROWSE_DIR 禁止填 /；缺失不静默回落（占位由 .env.example 提供）
# 用法：LOCAL_WEB_PORT=9999 ./scripts/detect-env.sh   （在 develop/devbox/local 下）
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${HERE}/.env"

# --- WEB_PORT：显式 env > 已有 .env > 默认 9999 -------------------------------
env_port="${LOCAL_WEB_PORT:-}"
dot_port=""
if [ -f "$ENV_FILE" ]; then
  # shellcheck disable=SC1090
  dot_port="$(grep -E '^WEB_PORT=' "$ENV_FILE" | tail -1 | cut -d= -f2- | tr -d '[:space:]')"
fi
if [ -n "$env_port" ]; then
  WEB_PORT_OUT="$env_port"
elif [ -n "$dot_port" ]; then
  WEB_PORT_OUT="$dot_port"   # 继承已有值，不覆盖
else
  WEB_PORT_OUT="9999"
fi

# --- SSH_PORT：默认只绑回环，不对外暴露（宿主只开放 9999）---------------------
SSH_OUT=""
if [ -f "$ENV_FILE" ]; then
  SSH_OUT="$(grep -E '^SSH_PORT=' "$ENV_FILE" | tail -1 | cut -d= -f2- | tr -d '[:space:]')"
fi
SSH_OUT="${SSH_PORT:-${SSH_OUT:-127.0.0.1:2222}}"

# --- LAN IP：首个非 127 地址 ---------------------------------------------------
LAN_IP="$(hostname -I 2>/dev/null | awk '{for(i=1;i<=NF;i++) if ($i !~ /^127\./) {print $i; exit}}')"
[ -n "$LAN_IP" ] || LAN_IP="127.0.0.1"
PUBLIC_URL_OUT="http://${LAN_IP}:${WEB_PORT_OUT}"

# --- 挂载目录（缺失给占位默认，强制校验交给 compose ${VAR:?}）-----------------
WB_WS=""
WB_BROWSE=""
if [ -f "$ENV_FILE" ]; then
  WB_WS="$(grep -E '^WB_WORKSPACE_DIR=' "$ENV_FILE" | tail -1 | cut -d= -f2- | tr -d '[:space:]')"
  WB_BROWSE="$(grep -E '^WB_HOST_BROWSE_DIR=' "$ENV_FILE" | tail -1 | cut -d= -f2- | tr -d '[:space:]')"
fi
WB_WS="${WB_WORKSPACE_DIR:-${WB_WS:-$HOME/workspace}}"
WB_BROWSE="${WB_HOST_BROWSE_DIR:-${WB_BROWSE:-$HOME}}"
if [ "$WB_BROWSE" = "/" ]; then
  echo "FATAL: WB_HOST_BROWSE_DIR 禁止填 /" >&2
  exit 1
fi

# --- 写出 .env（键值全量重写；不影响 .env 中其他用户自定义键）----------------
tmp="$(mktemp)"
{
  echo "# 由 detect-env.sh 于 $(date '+%Y-%m-%dT%H:%M:%S%z') 生成（local 部署）"
  echo "WEB_PORT=${WEB_PORT_OUT}"
  echo "SSH_PORT=${SSH_OUT}"
  echo "PUBLIC_URL=${PUBLIC_URL_OUT}"
  echo "DEVBOX_PROFILE=local"
  echo "ENABLE_PORTAL_AUTH=0"
  echo "ENABLE_VPN=0"
  echo "ENABLE_TLS=0"
  echo "SCHEME=http"
  echo "ENABLE_DSH=1"
  echo "ENABLE_MAGPIE=1"
  echo "WB_WORKSPACE_DIR=${WB_WS}"
  echo "WB_HOST_BROWSE_DIR=${WB_BROWSE}"
} > "$tmp"
mv "$tmp" "$ENV_FILE"

echo "[detect-env] WEB_PORT=${WEB_PORT_OUT}  PUBLIC_URL=${PUBLIC_URL_OUT}"
echo "[detect-env] SSH_PORT=${SSH_OUT}（仅回环）"
echo "[detect-env] WB_WORKSPACE_DIR=${WB_WS}  WB_HOST_BROWSE_DIR=${WB_BROWSE}"
echo "[detect-env] .env 已写入：${ENV_FILE}"
