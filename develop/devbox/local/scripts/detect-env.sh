#!/usr/bin/env bash
# =============================================================================
# detect-env.sh —— 本地部署环境探测，生成 .env（v8 迭代 I1）
#
# 用途：探测本机 LAN IPv4 与 hostname，在 develop/devbox/local/.env 写入本地场景默认值。
# .env 已被 .gitignore 排除（**/.env），仅本地保留，不含任何明文口令。
# 用法：
#   ./detect-env.sh              # 生成/覆盖 .env（保留用户已设的口令字段）
#   OUTPUT=/path/to/.env ./detect-env.sh
#   DETECT_ONLY=1 ./detect-env.sh  # 只打印探测结果，不写文件
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
LOCAL_DIR="$(cd "$HERE/.." && pwd)"
OUTPUT="${OUTPUT:-$LOCAL_DIR/.env}"

# 首个非 127 的 LAN IPv4（与 gen-homepage C 类卡片同源）
LAN_IP="$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -vE '^(127\.|$)' | head -1 || true)"
HOSTNAME_S="$(hostname -s 2>/dev/null || echo devbox)"
[ -z "$LAN_IP" ] && LAN_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | grep -oE 'src [0-9.]+' | awk '{print $2}' | head -1 || true)"

if [ -z "$LAN_IP" ]; then
  echo "[detect-env] 未能探测 LAN IPv4，请用 OUTPUT 手工填写 .env" >&2
  exit 1
fi

if [ "${DETECT_ONLY:-0}" = "1" ]; then
  printf 'LAN_IP=%s\nHOSTNAME=%s\n' "$LAN_IP" "$HOSTNAME_S"
  exit 0
fi

# 保留已存在 .env 中的口令/自定义值：只覆盖本地场景固定键，其他键原样保留
declare -A KEEP=()
if [ -f "$OUTPUT" ]; then
  while IFS='=' read -r k v; do
    case "$k" in ''|\#*) continue ;; esac
    KEEP["$k"]="$v"
  done < "$OUTPUT"
fi

umask 077
{
  echo "# 由 detect-env.sh 生成（本地部署外壳）；LAN_IP=$LAN_IP  hostname=$HOSTNAME_S"
  echo "DEVBOX_PROFILE=local"
  echo "PUBLIC_URL=http://${LAN_IP}:8080"
  echo "DEVBOX_EXTRA_TRUSTED_HOSTS=${LAN_IP} ${HOSTNAME_S}"
  echo "ENABLE_PORTAL_AUTH=0"
  echo "ENABLE_VPN=0"
  echo "ENABLE_TLS=0"
  echo "WEB_PORT=8080"
  # 透传保留项（跳过本脚本固定键）
  for k in $(printf '%s\n' "${!KEEP[@]}" | sort); do
    case "$k" in
      DEVBOX_PROFILE|PUBLIC_URL|DEVBOX_EXTRA_TRUSTED_HOSTS|ENABLE_PORTAL_AUTH|ENABLE_VPN|ENABLE_TLS|WEB_PORT) continue ;;
    esac
    printf '%s=%s\n' "$k" "${KEEP[$k]}"
  done
} > "$OUTPUT"
chmod 600 "$OUTPUT"
echo "[detect-env] 已生成 $OUTPUT（LAN_IP=$LAN_IP，无明文口令，权限 600）"
