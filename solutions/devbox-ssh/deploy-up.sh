#!/usr/bin/env bash
# deploy-up.sh —— v17 P2/P3：deploy-state.yaml（本地凭据汇总）-> compose env 注入并拉起
# 用法：./deploy-up.sh [compose 参数...]（默认 up -d）。镜像 digest 由 mirrors.lock.json 锁定注入。
set -euo pipefail
cd "$(dirname "$0")"
STATE=deploy-state/devbox-ssh-config.yaml   # v20-AC：唯一配置源（三层 meta/config+credentials/generated；deploy-state/ 目录挂载供容器回写 generated）
[ -f "$STATE" ] || { echo "缺少 $STATE（参考 devbox-ssh-config.yaml.example；mkdir -p deploy-state 后 cp 填写）" >&2; exit 1; }
source tools/runtime/config-lib.sh 2>/dev/null || true   # cfg_migrate_lock 用（读取仍走下方 python 单文件）
mkdir -p deploy-state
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
    f"WEB_PORT={g('config','ports','web', d='8000')}",
    f"SSH_PORT={g('config','ports','ssh', d='2222')}",
    f"DEV_PASSWORD={g('credentials','dev_password')}",
    f"ROOT_PASSWORD={g('credentials','root_password')}",
    f"MAGPIE_WEB_KEY={g('credentials','magpie_web_key')}",
    f"MAGPIE_GATEWAY_KEY={g('credentials','magpie_gateway_key')}",
    f"MAGPIE_PROVIDERS={g('config','magpie','providers')}",
    f"TS_NODE_NAME={g('generated','tailscale','hostname')}",
    f"TS_AUTHKEY={g('credentials','ts_authkey')}",
    f"MAGICDNS_SUFFIX={g('generated','tailscale','magicdns_suffix')}",
    f"LAN_IP={g('config','lan_ip')}",
    f"TAILSCALE_API_KEY={g('credentials','ts_api_key')}",
    f"ENABLE_DSH={g('config','entries','dsh', d='1')}",
    f"ENABLE_MAGPIE={g('config','entries','magpie', d='1')}",
    f"ENABLE_TAILSCALE={g('config','entries','tailscale', d='1')}",
    f"ENABLE_TLS={g('config','entries','tls', d='1')}",
    f"ENABLE_PORTAL_AUTH={g('config','entries','portal_auth', d='0')}",
    f"ENABLE_VPN={g('config','entries','vpn', d='0')}",
    f"ENABLE_CONSOLE={g('config','entries','console', d='0')}",   # v19 R39：控制台托管服务自启动开关
    f"WB_WORKSPACE_DIR={g('config','mounts','workspace_dir')}",
    f"WB_HOST_BROWSE_DIR={g('config','mounts','host_browse_dir')}",
]
# v18：SCHEME/PUBLIC_URL 由 tls 开关与端口推导（全站 https 口径单一来源）
_tls = g('config','entries','tls', d='1') in ('1','true','True')
_scheme = 'https' if _tls else 'http'
lines.append(f"SCHEME={_scheme}")
lines.append(f"PUBLIC_URL={_scheme}://{g('config','lan_ip', d='127.0.0.1')}:{g('config','ports','web', d='8000')}")
img = g('config','images')
res = g('generated','images_resolved')
lines.append(f"DEVBOX_IMAGE={img.get('devbox') or 'ghcr.io/zeek-zhao/devbox-dsh:dsh'}")   # v19：空值兜底默认 DSH 应用层
_ts_res, _mp_res = res.get('tailscale') or '', res.get('magpie') or ''
if img.get('tailscale'): lines.append(f"TS_IMAGE={img['tailscale']}")
elif _ts_res:            lines.append(f"TS_IMAGE={_ts_res}")
if img.get('magpie'):    lines.append(f"MAGPIE_IMAGE={img['magpie']}")
elif _mp_res:            lines.append(f"MAGPIE_IMAGE={_mp_res}")
# v20-P1：E4 D3 遗留 gap 补齐——gateway 段（外部 magpie-gw 网关）渲染；url 空 = 兼容模式（回环 3425）
_gw_url = g('config','gateway','url')
if _gw_url:
    lines.append(f"MAGPIE_GW_URL={_gw_url}")
    lines.append(f"MAGPIE_GW_USAGE_KEY={g('config','gateway','usage_key')}")
    lines.append(f"MAGPIE_PANEL_BASE={_gw_url}")   # v20-P1：/magpie 面板反代与 gw 同源（45-gw 探测目标一致）
lock_path = sys.argv[2]
if not (img.get('tailscale') and img.get('magpie')) and (_ts_res == '' or _mp_res == '') and os.path.exists(lock_path):
    lk = json.load(open(lock_path))
    for name, key in (("tailscale","TS_IMAGE"), ("magpie","MAGPIE_IMAGE")):
        e = lk.get(name, {})
        dig = e.get("digest") or (e.get("image") or "")
        repo = f"ghcr.io/zeek-zhao/{name}"
        val = f"{repo}@{dig}" if dig.startswith("sha256:") else (f"{repo}:{e['tag']}" if e.get("tag") else "")
        if val and not (img.get(name)):
            lines.append(f"{key}={val}")   # 首启兜底；cfg_migrate_lock 已由 bash 层回写 generated 供下次直读
print("\n".join(lines))
PY
if [ "${1:-}" = "up" ]; then
  docker compose -p devbox --env-file "$ENVF" "$@"
  _rc=$?
  _cname="${DEVBOX_NAME:-devbox}-ts"
  if docker exec "$_cname" tailscale status --peers=false >/dev/null 2>&1; then
    docker exec "$_cname" tailscale serve reset >/dev/null 2>&1 || true
    if docker exec "$_cname" tailscale serve --bg "http://127.0.0.1:${SERVE_UPSTREAM_PORT:-18081}" >/dev/null 2>&1; then
      echo "[deploy-up] tailscale serve: https://<node>.${MAGICDNS_SUFFIX:-tailnet} -> http://127.0.0.1:${SERVE_UPSTREAM_PORT:-18081}（Caddy serve 明文回源口）"
    else
      echo "[deploy-up] WARN: tailscale serve 设置失败（CLI 语法或 tailnet 不可达），TS 443 域名入口暂不可用" >&2
    fi
  else
    echo "[deploy-up] WARN: devbox-ts 未就绪，跳过 serve 设置（容器 healthy 后可手动执行）" >&2
  fi
  exit $_rc
fi
exec docker compose -p devbox --env-file "$ENVF" "$@"
