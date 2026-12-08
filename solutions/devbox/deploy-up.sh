#!/usr/bin/env bash
# deploy-up.sh —— v17 P2/P3：deploy-state.yaml（本地凭据汇总）-> compose env 注入并拉起
# 用法：./deploy-up.sh [compose 参数...]（默认 up -d）。镜像 digest 由 mirrors.lock.json 锁定注入。
set -euo pipefail
cd "$(dirname "$0")"
STATE=deploy-state.yaml
[ -f "$STATE" ] || { echo "缺少 $STATE（参考 deploy-state.yaml.example）" >&2; exit 1; }
LOCK=config/mirrors.lock.json
ENVF=$(mktemp /tmp/deploy-env.XXXXXX); trap 'rm -f "$ENVF"' EXIT
python3 - "$STATE" "$LOCK" > "$ENVF" <<'PY'
import sys, json, os
import yaml
st = yaml.safe_load(open(sys.argv[1]))
def g(*p, d=""):
    c = st
    for k in p:
        c = c.get(k, {}) if isinstance(c, dict) else {}
    return c if c is not None else d
lines = [
    f"WEB_PORT={g('ports','web', d='8000')}",
    f"SSH_PORT={g('ports','ssh', d='2222')}",
    f"DEV_PASSWORD={g('credentials','dev_password')}",
    f"ROOT_PASSWORD={g('credentials','root_password')}",
    f"MAGPIE_WEB_KEY={g('credentials','magpie_web_key')}",
    f"MAGPIE_GATEWAY_KEY={g('credentials','magpie_gateway_key')}",
    f"MAGPIE_PROVIDERS={g('magpie','providers')}",
    f"TS_NODE_NAME={g('tailscale','node_name')}",
    f"TS_AUTHKEY={g('tailscale','authkey')}",
    f"MAGICDNS_SUFFIX={g('tailscale','magicdns_suffix')}",
    f"LAN_IP={g('meta','lan_ip')}",
    f"TAILSCALE_API_KEY={g('tailscale','api_key')}",
    f"ENABLE_DSH={g('services','dsh', d='1')}",
    f"ENABLE_MAGPIE={g('services','magpie', d='1')}",
    f"ENABLE_TAILSCALE={g('services','tailscale', d='1')}",
    f"ENABLE_TLS={g('services','tls', d='1')}",
]
img = g('images')
if img.get('devbox'):    lines.append(f"DEVBOX_IMAGE={img['devbox']}")
if img.get('tailscale'): lines.append(f"TS_IMAGE={img['tailscale']}")
if img.get('magpie'):    lines.append(f"MAGPIE_IMAGE={img['magpie']}")
lock_path = sys.argv[2]
if not img.get('tailscale') and os.path.exists(lock_path):
    lk = json.load(open(lock_path))
    for name, key in (("tailscale","TS_IMAGE"), ("magpie","MAGPIE_IMAGE")):
        e = lk.get(name, {})
        dig = e.get("digest") or (e.get("image") or "")
        repo = f"ghcr.io/zeek-zhao/{name}"
        if dig.startswith("sha256:"): lines.append(f"{key}={repo}@{dig}")
        elif e.get("tag"):            lines.append(f"{key}={repo}:{e['tag']}")
print("\n".join(lines))
PY
exec docker compose -p devbox --env-file "$ENVF" "$@"
