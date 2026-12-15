#!/usr/bin/env bash
# =============================================================================
# gw-caddy.sh —— 网关 caddy 启动包装：等 gw-render 首渲染产物就绪再 exec（v23 GW-1）
# 背景：supervisord autostart 按 priority 同批拉起，无跨进程启动依赖编排；若 caddy 先于
#   gw-render 完成首渲染启动，`caddy run --config` 因产物未落而快速退出，STARTING 期内
#   连续失败会迅速烧尽 startretries 进入 FATAL。本包装在 exec 前等待产物出现，消除时序竞态。
# 用法：gw-caddy.sh（supervisord.conf.tmpl [program:caddy] command 指向本脚本）
#   GW_CADDY_CONFIG  产物路径，默认 /run/devbox-gw/Caddyfile（与 gw-render --out 默认一致）
#   GW_CADDY_WAIT    最长等待秒，默认 30；超时仍尝试启动——caddy 自身报配置缺失，
#                    由 supervisord autorestart 兜底重试（失败原因留日志可查）
# 依赖：bash、caddy（exec 目标）。
# =============================================================================
set -u
CFG="${GW_CADDY_CONFIG:-/run/devbox-gw/Caddyfile}"
WAIT="${GW_CADDY_WAIT:-30}"
i=0
while [ ! -f "$CFG" ] && [ "$i" -lt "$WAIT" ]; do
  sleep 1
  i=$((i + 1))
done
if [ ! -f "$CFG" ]; then
  echo "[gw-caddy] 等待 ${WAIT}s 未见 ${CFG}（gw-render 可能失败），仍尝试启动以复现错误" >&2
fi
exec caddy run --config "$CFG"
