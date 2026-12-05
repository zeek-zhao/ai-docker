#!/usr/bin/env bash
# 90-smoke.sh —— 前台守护（Caddy 主进程）
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

wait_forever() {
wait "$CADDY_PID"
}
