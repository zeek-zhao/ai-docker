#!/usr/bin/env bash
# =============================================================================
# ts-entrypoint.sh —— devbox-ts sidecar 入口（SP-DVBOX-004 §6 · IMG-LAYER-002）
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
        --hostname="${TS_NODE_NAME:-devbox-ts}" \
        --accept-dns=false ${TS_EXTRA_ARGS:---accept-routes}; then
      echo "[ts-entrypoint] tailscale up 完成（node=${TS_NODE_NAME:-devbox-ts}）"
      _ok=1; break
    fi
    echo "[ts-entrypoint] tailscale up 失败（${_i}/30），${TS_UP_RETRY_SLEEP}s 后重试"; sleep "${TS_UP_RETRY_SLEEP}"
  done
  # serve：登录成功后生效（证书由 Tailscale 自动管理）
  if [ "${_ok}" = "1" ] && [ -f "${TS_SERVE_CONFIG}" ]; then
    sleep "${TS_SERVE_DELAY}"
    if tailscale --socket="${TS_SOCKET}" serve --config="${TS_SERVE_CONFIG}"; then
      echo "[ts-entrypoint] serve 已生效：${TS_SERVE_CONFIG}（443 → 127.0.0.1:8000）"
    else
      echo "[ts-entrypoint] 警告：serve 配置失败，可登录后手动重跑"
    fi
  fi
else
  echo "[ts-entrypoint] 未设置 TS_AUTHKEY（env TS_AUTHKEY / TS_AUTHKEY_FILE / ~/.config/devbox/tailscale-authkey 均空）——仅启动 tailscaled，等待外部登录"
fi

if [ "${TS_CLEANUP_ENABLE:-0}" = "1" ] && [ -n "${TS_CLEANUP_HOSTNAME:-}" ]; then
  bash /usr/local/share/devbox/tools/runtime/ts-cleanup.sh "${TS_CLEANUP_HOSTNAME}" --loop &
fi

wait
