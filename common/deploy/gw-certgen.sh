#!/usr/bin/env bash
# =============================================================================
# gw-certgen.sh —— 网关 TLS 自签对生成器（GW-6 运行期事实源收敛批次）
# 职责：生成/刷新 /var/lib/devbox/tls/{cert,key}.pem（gw-render tls 文件指令固定消费，
#   文件指令对任意 host 生效；SAN 记录 LAN/TS 入口便于链路排查）。
# 用法：gw-certgen.sh [--force]
#   默认：证书对已存在且非空则跳过（不覆盖，与旧内联块口径一致）；
#   --force：强制重签（ts-entry 运行期 FQDN 收敛专用：节点真名 up 后才诞生，
#   安装期派生 TS_NAME 可能缺节点名前缀，须以 Self.DNSName 重签 SAN）。
# env 输入：
#   LAN_IP / TS_IP      SAN 追加项（缺省跳过）
#   TS_NAME             TS 短域名/全名 SAN 追加项
#   GW_TS_NAME_RUNTIME  运行期真名覆盖（优先于 TS_NAME）
# 退出码：0 生成/刷新成功或无需动作；1 生成失败（openssl 缺席等）。
# =============================================================================
set -u
TLS_DIR=/var/lib/devbox/tls
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1
TS_NAME="${GW_TS_NAME_RUNTIME:-${TS_NAME:-}}"
if [ "${FORCE}" = "0" ] && [ -s "${TLS_DIR}/cert.pem" ] && [ -s "${TLS_DIR}/key.pem" ]; then
  exit 0
fi
mkdir -p "${TLS_DIR}"
_san="IP:127.0.0.1,DNS:localhost"
[ -n "${LAN_IP:-}" ] && _san="${_san},IP:${LAN_IP}"
[ -n "${TS_IP:-}" ] && _san="${_san},IP:${TS_IP}"
[ -n "${TS_NAME}" ] && _san="${_san},DNS:${TS_NAME}"
if openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "${TLS_DIR}/key.pem" -out "${TLS_DIR}/cert.pem" \
    -subj "/CN=devbox" -addext "subjectAltName=${_san}" >/dev/null 2>&1; then
  chmod 600 "${TLS_DIR}/key.pem"
  echo "[gw-certgen] TLS 自签对已${FORCE:+刷新}生成：${TLS_DIR}/（SAN=${_san}）"
  exit 0
fi
echo "[gw-certgen] 警告：TLS 自签对生成失败（openssl 缺席？）——caddy tls 指令将缺文件，按需挂载证书" >&2
exit 1
