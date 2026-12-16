#!/usr/bin/env bash
# =============================================================================
# ts-entrypoint.sh —— devbox-gw sidecar 入口（SP-DVBOX-004 §6 · IMG-LAYER-002）
# 职责：tailscaled 常驻 → authkey 登录 → serve（TS_SERVE_CONFIG，443 → 共享 netns Caddy:8000）
#       → 可选孤儿设备清理常驻（RT-004）。本容器与 devbox-ssh 共享网络栈（network_mode）。
# 环境变量：
#   TS_AUTHKEY          登录密钥（docs/19 登记注入名；必填才会 up，缺省仅启动 tailscaled 等待外部登录）。
#                       KEY-03：支持三级通道——env TS_AUTHKEY 优先 → TS_AUTHKEY_FILE（env 可覆盖路径）
#                       → 默认 ~/.config/devbox/tailscale-authkey（渲染产物/手工放置），
#                       通道语义对齐 common/config/credentials.sh（镜像内副本，构建期 COPY）
#   TS_NODE_NAME        节点名（detect-env 首启生成并持久化）
#   TS_SERVE_CONFIG     serve 配置路径（默认 /opt/devbox/ts/config/ts-serve.json）
#   TS_STATE_DIR        tailscaled state 目录（默认 /var/lib/tailscale，卷挂载持久化）
#   TS_EXTRA_ARGS       tailscale up 附加参数（默认 --accept-routes）
#   TS_TAILSCALED_EXTRA tailscaled 附加参数
#   TS_CLEANUP_ENABLE / TS_CLEANUP_HOSTNAME  孤儿设备清理常驻开关/目标（默认关）
#   TS_UP_RETRY_SLEEP    up 重试间隔秒（默认 10；测试缝，离线桩用例可调小）
#   TS_SERVE_DELAY       serve 前等待秒（默认 3；测试缝，同上）
# 工具调用点（TS-04）：ts-cleanup 为镜像内副本固定路径；common/ts 技术库位于
# /opt/devbox/common/ts（构建期 COPY，PATH 已注入，可按名调用 ts-cli/extract-hosts.sh）。
# =============================================================================
set -uo pipefail
TS_UP_RETRY_SLEEP="${TS_UP_RETRY_SLEEP:-10}"
TS_SERVE_DELAY="${TS_SERVE_DELAY:-3}"
TS_STATE_DIR="${TS_STATE_DIR:-/var/lib/tailscale}"
TS_SOCKET="${TS_SOCKET:-${TS_STATE_DIR}/tailscaled.sock}"
TS_SERVE_CONFIG="${TS_SERVE_CONFIG:-/opt/devbox/ts/config/ts-serve.json}"
mkdir -p "${TS_STATE_DIR}"

# TS 凭证通道（KEY-03 · 2026-12-15，对齐 common/config/credentials.sh：env 优先三级通道）
#   1) env TS_AUTHKEY（docs/19 登记注入名，compose -e 注入同属此级）
#   2) TS_AUTHKEY_FILE（env 可覆盖路径）/ 默认 ~/.config/devbox/tailscale-authkey（渲染产物）
#   3) credentials.sh 副本缺席时保留 env 直值兜底（向后兼容，行为与 KEY-03 前一致）
CRED_LIB="${DEVBOX_CRED_LIB:-/opt/devbox/common/config/credentials.sh}"
ts_authkey="${TS_AUTHKEY:-}"
if [ -z "$ts_authkey" ] && [ -f "$CRED_LIB" ]; then
  # shellcheck source=/dev/null
  . "$CRED_LIB"
  ts_authkey=$(cred_channel_get TS_AUTHKEY TS_AUTHKEY_FILE "${HOME:-}/.config/devbox/tailscale-authkey" 2>/dev/null || true)
fi

echo "[ts-entrypoint] 启动 tailscaled（state=${TS_STATE_DIR}）"
tailscaled --state="${TS_STATE_DIR}/tailscaled.state" --socket="${TS_SOCKET}" \
  ${TS_TAILSCALED_EXTRA:-} &

if [ -n "$ts_authkey" ]; then
  _ok=0
  for _i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
    if tailscale --socket="${TS_SOCKET}" up \
        --authkey="${ts_authkey}" \
        --hostname="${TS_NODE_NAME:-devbox-gw}" \
        --accept-dns=false ${TS_EXTRA_ARGS:---accept-routes}; then
      echo "[ts-entrypoint] tailscale up 完成（node=${TS_NODE_NAME:-devbox-gw}）"
      _ok=1; break
    fi
    echo "[ts-entrypoint] tailscale up 失败（${_i}/30），${TS_UP_RETRY_SLEEP}s 后重试"; sleep "${TS_UP_RETRY_SLEEP}"
  done
  # serve：登录成功后生效（证书由 Tailscale 自动管理）
  if [ "${_ok}" = "1" ] && [ -f "${TS_SERVE_CONFIG}" ]; then
    sleep "${TS_SERVE_DELAY}"
    # GW-6 真机批次（tailscale 1.106.4 CLI 对齐）：旧 `serve --config=<file>` 旗标已从
    #   CLI 移除（flag provided but not defined: -config），改用新 serve 语法；
    #   https+insecure:// 等价旧配置 TSInsecureSkipVerify（上游 Caddy 为自签 TLS）。
    #   TS_SERVE_CONFIG 文件保留作为 serve 启用开关（存在即 serve，443 → WEB_PORT）。
    if tailscale --socket="${TS_SOCKET}" serve --bg "https+insecure://127.0.0.1:${WEB_PORT:-8000}"; then
      echo "[ts-entrypoint] serve 已生效：443 → https+insecure://127.0.0.1:${WEB_PORT:-8000}"
    else
      echo "[ts-entrypoint] 警告：serve 配置失败，可登录后手动重跑"
    fi
  fi
else
  echo "[ts-entrypoint] 未设置 TS_AUTHKEY（env TS_AUTHKEY / TS_AUTHKEY_FILE / ~/.config/devbox/tailscale-authkey 均空）——仅启动 tailscaled，等待外部登录"
fi

# ---- 运行期事实源收敛（GW-6 真机批次）：节点 FQDN 在 up 后才诞生，安装期派生的
#   TS_NAME 可能缺节点名前缀（如 TS_NAME=<tailnet>.ts.net 而真名
#   <node>.<tailnet>.ts.net）。以 Self.DNSName 为准：不符时刷新 TLS 自签 SAN
#   （gw-certgen.sh --force）+ 落 /run/devbox-gw/ts-facts + 触发 gw-reload --once
#   重渲染（gw-render 读 ts-facts 覆盖 TS_NAME）。ts.state 卷持久化使复启时
#   Self.DNSName 可即时取到，收敛块每次启动幂等执行。----
_fqdn=$(tailscale --socket="${TS_SOCKET}" status --json 2>/dev/null \
  | python3 -c 'import json,sys
try: print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))
except Exception: pass' 2>/dev/null || true)
_tsip=$(tailscale --socket="${TS_SOCKET}" ip -4 2>/dev/null | head -1 || true)
_need=0
[ -n "${_fqdn:-}" ] && [ "${_fqdn}" != "${TS_NAME:-}" ] && _need=1
[ -n "${_tsip:-}" ] && [ "${_tsip}" != "${TS_IP:-}" ] && _need=1
if [ "${_need}" = "1" ]; then
  echo "[ts-entrypoint] 运行期事实 FQDN=${_fqdn:-<无>} TS_IP=${_tsip:-<无>}（env TS_NAME=${TS_NAME:-<空>} TS_IP=${TS_IP:-<空>}）→ 收敛证书与 Caddyfile"
  mkdir -p /run/devbox-gw
  { [ -n "${_fqdn:-}" ] && printf 'TS_NAME=%s\n' "${_fqdn}"; [ -n "${_tsip:-}" ] && printf 'TS_IP=%s\n' "${_tsip}"; } > /run/devbox-gw/ts-facts
  if [ -x /opt/devbox/gw/bin/gw-certgen.sh ]; then
    GW_TS_NAME_RUNTIME="${_fqdn}" /opt/devbox/gw/bin/gw-certgen.sh --force \
      || echo "[ts-entrypoint] 警告：证书刷新失败（保留旧证书对）"
  fi
  if [ -x /opt/devbox/gw/bin/gw-reload.sh ]; then
    /opt/devbox/gw/bin/gw-reload.sh --once || echo "[ts-entrypoint] 警告：gw-reload --once 失败（gw-reload 守护将补渲染）"
  fi
fi

if [ "${TS_CLEANUP_ENABLE:-0}" = "1" ] && [ -n "${TS_CLEANUP_HOSTNAME:-}" ]; then
  bash /usr/local/share/devbox/tools/runtime/ts-cleanup.sh "${TS_CLEANUP_HOSTNAME}" --loop &
fi

wait
