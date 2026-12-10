#!/usr/bin/env bash
# WP-004 §3 回归测试：start-devbox.sh 的 profile 加载逻辑
# 验证：① profile 相对路径正确（develop/devbox/workbuddy/scripts → solutions/devbox 四级）
#       ② profile 默认值生效 ③ 调用者显式 export 优先 ④ 行尾注释不污染值
# 运行：bash develop/devbox/workbuddy/tests/profile-load.test.sh
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

SCRIPT_DIR="$ROOT/scripts"
DEVBOX_ROOT="$(cd "$SCRIPT_DIR/../../../../solutions/devbox" && pwd)"
[ -d "$DEVBOX_ROOT" ] || { echo "FAIL profile 路径解析错误: $DEVBOX_ROOT"; exit 1; }
echo "PASS profile 路径解析: $DEVBOX_ROOT"

# 与 start-devbox.sh 保持一致的加载函数
load_profile() {
  local f="$1" line key val
  [ -f "$f" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    key="${line%%=*}"; val="${line#*=}"
    val="$(printf '%s' "$val" | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//')"
    val="${val%\"}"; val="${val#\"}"
    case "$key" in ''|*[!A-Za-z0-9_]*) continue ;; esac
    if [ -z "${!key+x}" ]; then export "$key=$val"; fi
  done < "$f"
}

# 场景1：workbuddy profile 默认值
unset ENABLE_TAILSCALE ENABLE_VPN ENABLE_PORTAL_AUTH DEVBOX_PROFILE TS_HOSTNAME
load_profile "$DEVBOX_ROOT/config/profiles/workbuddy.env"
[ "$ENABLE_TAILSCALE" = "1" ] && [ "$ENABLE_VPN" = "1" ] && [ "$ENABLE_PORTAL_AUTH" = "1" ] \
  && [ "$TS_HOSTNAME" = "devbox" ] && [ "$DEVBOX_PROFILE" = "workbuddy" ] \
  && echo "PASS workbuddy profile 默认值（行尾注释已剥离）" || { echo "FAIL workbuddy profile 默认值"; exit 1; }

# 场景2：local profile（普通机器：内部代理 + 本地 Xray VPN，不开公网门户鉴权）
# W2-5 起 local.env 的 ENABLE_VPN=1（本地也要 Xray 代理），8c86c1f 改了配置却漏改此断言；
# 本轮同步断言以匹配当前设计口径（ENABLE_VPN=1 / ENABLE_PORTAL_AUTH=0）。
unset ENABLE_TAILSCALE ENABLE_VPN ENABLE_PORTAL_AUTH DEVBOX_PROFILE
load_profile "$DEVBOX_ROOT/config/profiles/local.env"
[ "$ENABLE_VPN" = "1" ] && [ "$ENABLE_PORTAL_AUTH" = "0" ] && [ "$DEVBOX_PROFILE" = "local" ] \
  && echo "PASS local profile（VPN=1 / 门户鉴权=0）" || { echo "FAIL local profile"; exit 1; }

# 场景3：显式 env 优先于 profile
unset ENABLE_TAILSCALE; load_profile "$DEVBOX_ROOT/config/profiles/workbuddy.env"
export ENABLE_TAILSCALE=0
load_profile "$DEVBOX_ROOT/config/profiles/workbuddy.env"
[ "$ENABLE_TAILSCALE" = "0" ] && echo "PASS 显式 env 优先" || { echo "FAIL 显式 env 优先"; exit 1; }

echo "==== profile-load: ALL PASS ===="
