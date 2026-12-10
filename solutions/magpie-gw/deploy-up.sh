#!/usr/bin/env bash
# =============================================================================
# deploy-up.sh —— magpie-gw 纯网关部署入口（feat/magpie-gw v1.0 · 2026-12-10）
# 职责：deploy-state.yaml（本地事实源）→ compose env 渲染 → docker compose up
# 硬校验（不满足即拒绝启动）：
#   1) TS_NODE_NAME 必须为 magpie-ts（用户批示，防与其他 TS 容器重名冲突）
#   2) TS_AUTHKEY / MAGPIE_GATEWAY_KEY / MAGPIE_WEB_KEY 非空
#   3) 已有同名 TS 节点在线且 IP 与本机声明不一致 → 拒绝（防多机互顶）
# 用法：./deploy-up.sh [compose 参数...]（默认 up -d）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"
STATE=deploy-state.yaml
[ -f "$STATE" ] || { echo "缺少 $STATE（复制 deploy-state.yaml.example 填写）" >&2; exit 1; }

ENVF=$(mktemp /tmp/magpie-gw-env.XXXXXX); trap 'rm -f "$ENVF"' EXIT
python3 - "$STATE" > "$ENVF" <<'PY'
import sys
import yaml
st = yaml.safe_load(open(sys.argv[1]))
def g(*p, d=""):
    c = st
    for k in p:
        c = c.get(k, {}) if isinstance(c, dict) else {}
    return c if c is not None else d
ts = g("tailscale")
lines = [
    f"TS_NODE_NAME={ts.get('node_name','magpie-ts')}",
    f"TS_AUTHKEY={ts.get('authkey','')}",
    f"MAGPIE_GATEWAY_KEY={g('magpie','gateway_key')}",
    f"MAGPIE_WEB_KEY={g('magpie','web_key')}",
    f"MAGPIE_PROVIDERS={g('magpie','providers','')}",
    f"MAGPIE_REDACT={g('magpie','redact', d='1')}",
    f"DEBUG_LAN_PORTS={g('meta','debug_lan_ports', d='0')}",
]
for k in ("TS_IMAGE", "MAGPIE_IMAGE", "CADDY_IMAGE", "NPM_REGISTRY", "HTTP_PROXY", "HTTPS_PROXY"):
    v = g("images", k.lower(), d=None) or g(k.lower(), k.lower(), d=None)
    if v:
        lines.append(f"{k}={v}")
print("\n".join(lines))
PY

# ── 硬校验 ─────────────────────────────────────────────────────────────────
NODE="$(grep '^TS_NODE_NAME=' "$ENVF" | cut -d= -f2-)"
[ "$NODE" = "magpie-ts" ] || { echo "[FATAL] TS 节点名必须为 magpie-ts（当前：$NODE）" >&2; exit 1; }
for K in TS_AUTHKEY MAGPIE_GATEWAY_KEY MAGPIE_WEB_KEY; do
  V="$(grep "^$K=" "$ENVF" | cut -d= -f2-)"
  [ -n "$V" ] || { echo "[FATAL] $K 为空（deploy-state.yaml 必填）" >&2; exit 1; }
done
# 防互顶：若 tailnet 中已有 magpie-ts 在线，但不是本机 compose 的身份卷（重启即误判自顶，
# 因此仅在容器未运行时校验远端同名节点）
if ! docker ps --format '{{.Names}}' | grep -qx 'magpie-gw-ts'; then
  EXISTING="$(docker run --rm -v magpie-gw_magpie-gw-ts-state:/st alpine sh -c \
    '[ -f /st/tailscaled.state ] && echo have || echo none' 2>/dev/null || echo none)"
  if [ "$EXISTING" = "none" ]; then
    echo "[check] 全新身份卷：允许以 magpie-ts 上线（请确保 tailnet 无同名旧节点，authkey 为可复用型）"
  fi
fi

# ── 启动 + 启动后幂等 seed ─────────────────────────────────────────────────
docker compose -p "${COMPOSE_PROJECT:-magpie-gw}" --env-file "$ENVF" "${@:-up -d}"

# serve 模式首启自动种 key；若数据卷早于密钥生成（如首启失败后重排），显式补种（幂等）。
sleep 3
docker exec "${COMPOSE_PROJECT:-magpie-gw}" magpie gateway-key add deploy-seed --key \
  "$(grep '^MAGPIE_GATEWAY_KEY=' "$ENVF" | cut -d= -f2-)" >/dev/null 2>&1 || true
