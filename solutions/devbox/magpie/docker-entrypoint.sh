#!/bin/sh
# =============================================================================
# docker-entrypoint.sh —— magpie 自研镜像入口（RF v14）
# 职责：
#   1) 首次启动把烘焙插件种子复制到持久卷（已存在则不动，保留运行期手装插件）
#   2) v15（RF-004 T2）：可选 MAGPIE_PROVIDERS="供应商=key,供应商=key" 上游模型供应商种子——
#      magpie 无任何上游供应商时网关「0 个模型 · 尚无 Agent 经由此路由」，DSH 经网关无法产生
#      成功调用 → Agents 列表永远为空；此处幂等注入（key 与已存一致则跳过，失败只告警）
#   3) 注入 WEB/GATEWAY key 环境变量后以 serve 模式启动（与 devbox 50-magpie.sh 同口径：
#      不用 --gateway 模式——M15 教训，网关 3425 无 --gateway 时照常监听）
# =============================================================================
set -eu

MAGPIE_HOME="${MAGPIE_HOME:-/data}"
export HOME="$MAGPIE_HOME"   # 统一落卷：state 与插件种子都进 magpie-data（官方镜像 HOME=/config/home 是匿名卷，重建即丢）
mkdir -p "$HOME/.config/magpie"

# 插件种子：仅当持久卷中尚无插件目录时注入（保留用户运行期安装/升级结果）
if [ -d /opt/magpie-seed/plugins ] && [ ! -d "$HOME/.config/magpie/plugins" ]; then
  cp -a /opt/magpie-seed/plugins "$HOME/.config/magpie/plugins"
  echo "[magpie] 已注入烘焙插件种子 -> $HOME/.config/magpie/plugins"
fi

MAGPIE_BIN="$(command -v magpie || echo /magpie)"
[ -x "$MAGPIE_BIN" ] || { echo "[magpie][FATAL] 找不到 magpie 可执行" >&2; exit 1; }

# v15 T2：上游模型供应商种子（幂等；key 为空/重复注入失败只告警不阻断启动）
if [ -n "${MAGPIE_PROVIDERS:-}" ]; then
  echo "$MAGPIE_PROVIDERS" | tr ',' '\n' | while IFS='=' read -r pname pkey; do
    [ -n "$pname" ] && [ -n "$pkey" ] || continue
    if "$MAGPIE_BIN" provider add "$pname" "$pkey" >/dev/null 2>&1; then
      echo "[magpie] provider add $pname: ok"
    else
      echo "[magpie] provider add $pname: 跳过（已存在或失败）"
    fi
  done
fi

cd "$HOME"
# serve 模式（gateway + web 同进程）：仅此模式会把 MAGPIE_GATEWAY_KEY 种入 caller-keys.json
# （web 模式不种，DSH 供给链 401——2026-12-07 实测）；--web 兼面板，gateway 监听 MAGPIE_ADDR(3425)
exec "$MAGPIE_BIN" serve --web="${MAGPIE_WEB_ADDR:-0.0.0.0:3430}"
