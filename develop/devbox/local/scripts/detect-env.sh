#!/usr/bin/env bash
# =============================================================================
# detect-env.sh —— local 部署配置渲染（DL-010，分支 local）
# 文档编号：DL-001 · 版本：v2.0 · 2026-12-07 · 维护人：zeek.zhao
# 变更（DL-010）：ENV 手工配置废弃 —— 唯一配置源为 config.yaml；
#   本脚本读取 config.yaml → 渲染生成 .env（compose 仍需 --env-file，故 .env
#   只是"生成物"：不入库、不手改、每次全量重写）。
# 用法：./scripts/detect-env.sh   （在 develop/devbox/local 下）
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CFG_FILE="${HERE}/config.yaml"
ENV_FILE="${HERE}/.env"

[ -f "$CFG_FILE" ] || { echo "FATAL: 缺少配置源 $CFG_FILE" >&2; exit 1; }

# --- yaml 扁平读取（两级：section.key；值内 # 注释剥离；引号剥离）-------------
yaml_get() { # $1=section.key（小写），输出原始值；不存在输出空串
  local sect="${1%%.*}" key="${1#*.}" val
  val="$(awk -v S="$sect" -v K="$key" '
    /^[[:space:]]*#/ { next }
    $0 ~ "^"S":" { insec=1; next }
    /^[^[:space:]#]/ { insec=0 }
    insec && $0 ~ "^[[:space:]]+"K":" {
      sub("^[[:space:]]+"K":[[:space:]]*", ""); print; exit
    }' "$CFG_FILE")"
  val="${val%%#*}"            # 行内注释剥离
  # 去首尾空白；成对引号剥离
  val="$(printf '%s' "$val" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
  if [ -n "$val" ]; then
    case "$val" in
      \"*\") val="${val#\"}"; val="${val%\"}" ;;
      \'*\') val="${val#\'}"; val="${val%\'}" ;;
    esac
  fi
  printf '%s' "$val"
}

bool() { case "$(yaml_get "$1")" in true|True|1) echo 1;; *) echo 0;; esac; }

# --- 各项读取与默认值 ---------------------------------------------------------
WEB_PORT="${LOCAL_WEB_PORT:-$(yaml_get network.web_port)}"; WEB_PORT="${WEB_PORT:-9999}"
SSH_OUT="$(yaml_get network.ssh_bind)"; SSH_OUT="${SSH_BIND_OVERRIDE:-${SSH_OUT:-127.0.0.1:2222}}"
PROFILE="$(yaml_get features.profile)"; PROFILE="${PROFILE:-local}"

PUBLIC_URL_CFG="$(yaml_get network.public_url)"
if [ -n "$PUBLIC_URL_CFG" ] && [ "$PUBLIC_URL_CFG" != "auto" ]; then
  PUBLIC_URL_OUT="$PUBLIC_URL_CFG"
else
  # 动态探测 LAN IP（去 IP 固化：任何环境部署均自动适配）
  LAN_IP="$(hostname -I 2>/dev/null | awk '{for(i=1;i<=NF;i++) if ($i !~ /^127\./) {print $i; exit}}')"
  [ -n "$LAN_IP" ] || LAN_IP="127.0.0.1"
  PUBLIC_URL_OUT="http://${LAN_IP}:${WEB_PORT}"
fi

WB_WS="$(yaml_get mounts.workspace_dir)";  WB_WS="${WB_WS:-$HOME/workspace}"
WB_BROWSE="$(yaml_get mounts.host_browse_dir)"; WB_BROWSE="${WB_BROWSE:-$HOME}"
[ "$WB_BROWSE" = "/" ] && { echo "FATAL: host_browse_dir 禁止填 /" >&2; exit 1; }

# --- 写出 .env（生成物；compose --env-file 契约不变）--------------------------
tmp="$(mktemp)"
{
  echo "# 由 detect-env.sh 于 $(date '+%Y-%m-%dT%H:%M:%S%z') 从 config.yaml 生成（勿手改）"
  echo "WEB_PORT=${WEB_PORT}"
  echo "SSH_PORT=${SSH_OUT}"
  echo "PUBLIC_URL=${PUBLIC_URL_OUT}"
  echo "DEVBOX_PROFILE=${PROFILE}"
  echo "ENABLE_PORTAL_AUTH=$(bool features.portal_auth)"
  echo "ENABLE_VPN=$(bool features.vpn)"
  echo "ENABLE_TLS=$(bool features.tls)"
  echo "SCHEME=$(yaml_get features.scheme)"
  echo "ENABLE_DSH=$(bool features.dsh)"
  echo "ENABLE_MAGPIE=$(bool features.magpie)"
  echo "ENABLE_TAILSCALE=$(bool features.tailscale)"
  echo "WB_WORKSPACE_DIR=${WB_WS}"
  echo "WB_HOST_BROWSE_DIR=${WB_BROWSE}"
  # DL-010：deploy.image 非空时写入 DEVBOX_IMAGE，compose 变更检测据此重建容器
  CFG_IMG="$(awk '/^deploy:/{f=1;next} f && /^[^[:space:]#]/{f=0} f && /^[[:space:]]+image:/{sub(/^[[:space:]]+image:[[:space:]]*/,"");sub(/[[:space:]]*#.*$/,"");gsub(/["'\'']/,"");print;exit}' "$CFG_FILE")"
  [ -n "$CFG_IMG" ] && echo "DEVBOX_IMAGE=${CFG_IMG}"
  # v14（RF）：TS/Magpie 镜像渲染——config 显式值优先；留空按 mirrors.lock.json digest 锁定
  LOCK_FILE="${REPO_ROOT:-$(cd "$HERE/../../.." && pwd)}/solutions/devbox/config/mirrors.lock.json"
  lock_image() { # $1=镜像名（tailscale/magpie）→ ghcr digest 锁定引用；锁缺失输出空
    [ -f "$LOCK_FILE" ] || return 0
    python3 -c "
import json
try: d=json.load(open('$LOCK_FILE'))
except Exception: raise SystemExit()
e=d.get('$1') or {}
dig=e.get('digest') or ''
print('ghcr.io/zeek-zhao/$1@'+dig if dig else '')" 2>/dev/null || true
  }
  TS_IMG_CFG="$(awk '/^deploy:/{f=1;next} f && /^[^[:space:]#]/{f=0} f && /^[[:space:]]+ts_image:/{sub(/^[[:space:]]+ts_image:[[:space:]]*/,"");sub(/[[:space:]]*#.*$/,"");gsub(/["'\'']/,"");print;exit}' "$CFG_FILE")"
  MP_IMG_CFG="$(awk '/^deploy:/{f=1;next} f && /^[^[:space:]#]/{f=0} f && /^[[:space:]]+magpie_image:/{sub(/^[[:space:]]+magpie_image:[[:space:]]*/,"");sub(/[[:space:]]*#.*$/,"");gsub(/["'\'']/,"");print;exit}' "$CFG_FILE")"
  TS_IMAGE_OUT="${TS_IMG_CFG:-$(lock_image tailscale)}"
  MAGPIE_IMAGE_OUT="${MP_IMG_CFG:-$(lock_image magpie)}"
  [ -n "$TS_IMAGE_OUT" ] && echo "TS_IMAGE=${TS_IMAGE_OUT}"
  [ -n "$MAGPIE_IMAGE_OUT" ] && echo "MAGPIE_IMAGE=${MAGPIE_IMAGE_OUT}"
  # v14：TS 节点名（devbox-<宿主短名>-<6位随机>，D4）——首启生成并持久化，重启沿用
  TS_NODE_FILE="${HERE}/.ts-node-name"
  if [ -s "$TS_NODE_FILE" ]; then
    TS_NODE_NAME_OUT="$(tr -d '[:space:]' < "$TS_NODE_FILE")"
  else
    _h="$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9-]+/-/g; s/-+/-/g' | cut -c1-20)"
    [ "$_h" = "" ] && _h="host"
    TS_NODE_NAME_OUT="devbox-${_h}-$(cat /proc/sys/kernel/random/uuid 2>/dev/null | tr -d '-' | cut -c1-6)"
    printf '%s' "$TS_NODE_NAME_OUT" > "$TS_NODE_FILE" && chmod 600 "$TS_NODE_FILE"
  fi
  echo "TS_NODE_NAME=${TS_NODE_NAME_OUT}"
  # v14：TS_AUTHKEY 从 values.yaml（tailscale.authKey）直读——只在 .env 落地（生成物，不入库）
  VALUES_FILE="${REPO_ROOT:-$(cd "$HERE/../../.." && pwd)}/solutions/devbox/config/values.yaml"
  if [ -f "$VALUES_FILE" ]; then
    TS_AUTHKEY_OUT="$(awk '/^  tailscale:/{f=1;next} /^[^[:space:]#]/{f=0} f && /^[[:space:]]+authKey:/{sub(/^[[:space:]]+authKey:[[:space:]]*/,"");sub(/[[:space:]]*#.*$/,"");gsub(/["'\'']/,"");print;exit}' "$VALUES_FILE")"
    [ -n "$TS_AUTHKEY_OUT" ] && echo "TS_AUTHKEY=${TS_AUTHKEY_OUT}"
  fi
} > "$tmp"
mv "$tmp" "$ENV_FILE"

echo "[detect-env] 配置源：config.yaml → 已渲染 .env"
echo "[detect-env] WEB_PORT=${WEB_PORT}  PUBLIC_URL=${PUBLIC_URL_OUT}"
echo "[detect-env] 开关 dsh=$(bool features.dsh) magpie=$(bool features.magpie) tailscale=$(bool features.tailscale)"
