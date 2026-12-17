#!/usr/bin/env bash
# =============================================================================
# selftest-tcp-probe.sh —— 容器内 tcp 探测（独立脚本版，v28-P0⁵）
# 用法: selftest-tcp-probe.sh <ctr> <port> → rc=0 可达
# 存在意义：shell 函数无法被 timeout exec（exit 127），脚本可；
#           外层 selftest-lib.sh 以 `${TO_CMD[@]} bash <本脚本>` 调用。
# 策略（v28-P0⁴ 同源）：bash /dev/tcp 优先；无 bash 容器退回
#           /proc/net/tcp{,6} LISTEN(st=0A) 十六进制端口解析，零外部工具依赖。
# =============================================================================
set -u
[ $# -eq 2 ] || { echo "usage: $0 <ctr> <port>" >&2; exit 2; }
ctr="$1"; port="$2"
hexp="$(printf '%04X' "$port")"
if docker exec "$ctr" sh -c 'command -v bash >/dev/null 2>&1' >/dev/null 2>&1; then
    docker exec "$ctr" bash -c "exec 3<>/dev/tcp/127.0.0.1/$port" >/dev/null 2>&1
else
    docker exec "$ctr" sh -c "awk 'NR>1 && \$4==\"0A\" && \$2 ~ /:$hexp\$/' /proc/net/tcp /proc/net/tcp6 2>/dev/null | grep -q ."
fi
