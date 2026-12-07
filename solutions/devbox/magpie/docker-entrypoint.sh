#!/bin/sh
# =============================================================================
# docker-entrypoint.sh —— magpie 自研镜像入口（RF v14）
# 职责：
#   1) 首次启动把烘焙插件种子复制到持久卷（已存在则不动，保留运行期手装插件）
#   2) 注入 WEB/GATEWAY key 环境变量后以 web 模式启动（与 devbox 50-magpie.sh 同口径：
#      不用 --gateway 模式——M15 教训，网关 3425 无 --gateway 时照常监听）
# =============================================================================
set -eu

MAGPIE_HOME="${MAGPIE_HOME:-/data}"
export HOME="${HOME:-$MAGPIE_HOME}"
mkdir -p "$HOME/.config/magpie"

# 插件种子：仅当持久卷中尚无插件目录时注入（保留用户运行期安装/升级结果）
if [ -d /opt/magpie-seed/plugins ] && [ ! -d "$HOME/.config/magpie/plugins" ]; then
  cp -a /opt/magpie-seed/plugins "$HOME/.config/magpie/plugins"
  echo "[magpie] 已注入烘焙插件种子 -> $HOME/.config/magpie/plugins"
fi

MAGPIE_BIN="$(command -v magpie || echo /magpie)"
[ -x "$MAGPIE_BIN" ] || { echo "[magpie][FATAL] 找不到 magpie 可执行" >&2; exit 1; }

cd "$HOME"
exec "$MAGPIE_BIN" web --addr "${MAGPIE_WEB_ADDR:-0.0.0.0:3430}" --no-open
