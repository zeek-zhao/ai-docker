#!/usr/bin/env bash
# =============================================================================
# detect-env.sh —— local 部署配置渲染（v18 统一配置）
# 文档编号：DL-001 · 版本：v3.0 · 2026-12-08 · 维护人：zeek.zhao
# 变更（v18/v19）：配置双源收敛 —— 唯一配置事实源 = solutions/devbox-ssh/deploy-state.yaml；
#   本脚本读取该 YAML → 渲染生成 .env（compose --env-file 契约不变）。
#   旧 develop/devbox/local/config.yaml 已废弃删除（迁移说明见 solutions/devbox-ssh/README.md）。
# 用法：./scripts/detect-env.sh   （在 develop/devbox/local 下）
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${HERE}/../../.." && pwd)"
CFG_FILE="${REPO_ROOT}/solutions/devbox-ssh/deploy-state.yaml"   # v19：配置面随 devbox-ssh
ENV_FILE="${DEVENV_OUT:-${HERE}/.env}"   # v20-P1：DEVENV_OUT 支持测试隔离输出

[ -f "$CFG_FILE" ] || { echo "FATAL: 缺少唯一配置源 $CFG_FILE" >&2; exit 1; }

# --- 经 python3+yaml 渲染（与 deploy-up.sh 同源同规则）------------------------
python3 - "$CFG_FILE" "$ENV_FILE" <<'PY'
import sys, json, os
import yaml

st = yaml.safe_load(open(sys.argv[1]))
def g(*p, d=""):
    c = st
    for k in p:
        if isinstance(c, dict) and k in c:
            c = c[k]
        else:
            return str(d)
    v = c if c is not None else d
    return "" if v is None else str(v)
def b(*p, d="0"):
    return "1" if g(*p, d=d) in ("1", "true", "True") else "0"

web = g('ports','web', d='9999')
ssh = g('ports','ssh', d='127.0.0.1:2222')
lan = g('meta','lan_ip', d='127.0.0.1')
tls = b('services','tls', d='1')
scheme = 'https' if tls == '1' else 'http'
pub = os.environ.get('PUBLIC_URL_OVERRIDE') or f"{scheme}://{lan}:{web}"

# TS 节点名：.ts-node-name 首启生成并持久化，重启沿用（D4）
here = os.path.dirname(sys.argv[2])
node_file = os.path.join(here, '.ts-node-name')
node = g('tailscale','node_name')
if os.path.isfile(node_file) and os.path.getsize(node_file) > 0:
    node = open(node_file).read().strip()
elif not node:
    import re, uuid
    h = re.sub(r'[^a-z0-9-]+', '-', os.uname().nodename.lower())[:20].strip('-') or 'host'
    node = f"devbox-{h}-{uuid.uuid4().hex[:6]}"
    open(node_file, 'w').write(node); os.chmod(node_file, 0o600)

lines = [
    f"WEB_PORT={web}",
    f"SSH_PORT={ssh}",
    f"PUBLIC_URL={pub}",
    f"DEVBOX_PROFILE={g('features','profile', d='local')}",
    f"ENABLE_PORTAL_AUTH={b('services','portal_auth')}",
    f"ENABLE_VPN={b('services','vpn')}",
    f"ENABLE_TLS={tls}",
    f"SCHEME={scheme}",
    f"ENABLE_DSH={b('services','dsh', d='1')}",
    f"ENABLE_MAGPIE={b('services','magpie', d='1')}",
    f"ENABLE_TAILSCALE={b('services','tailscale', d='1')}",
    f"WB_WORKSPACE_DIR={g('mounts','workspace_dir')}",
    f"WB_HOST_BROWSE_DIR={g('mounts','host_browse_dir')}",
    f"TS_NODE_NAME={node}",
    f"TS_AUTHKEY={g('tailscale','authkey')}",
    f"MAGICDNS_SUFFIX={g('tailscale','magicdns_suffix')}",
]
if g('images','devbox'):
    lines.append(f"DEVBOX_IMAGE={g('images','devbox')}")
else:
    lines.append("DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox-dsh:latest")   # v19：默认 DSH 应用层镜像

# 镜像锁定：images.tailscale/magpie 显式值优先；留空按 mirrors.lock.json digest
# v19：锁文件随 devbox-ssh 方案根（脚本自定位，免受调用方传参影响）
_repo_root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(sys.argv[0])), '..', '..', '..'))
lock_path = os.path.join(_repo_root, 'solutions', 'devbox-ssh', 'config', 'mirrors.lock.json')
def lock(name):
    try:
        e = json.load(open(lock_path)).get(name) or {}
    except Exception:
        return ""
    dig = e.get('digest') or ''
    return f"ghcr.io/zeek-zhao/{name}@{dig}" if dig else ""
ts_img = g('images','tailscale') or lock('tailscale')
mp_img = g('images','magpie') or lock('magpie')
if ts_img: lines.append(f"TS_IMAGE={ts_img}")
if mp_img: lines.append(f"MAGPIE_IMAGE={mp_img}")

# v20 D2/E4：Magpie 独立化（magpie-gw 栈）——DSH provider 走外部网关
gw_url = g('gateway', 'url')
gw_key = g('gateway', 'usage_key')
if gw_url:
    lines.append(f"MAGPIE_GW_URL={gw_url}")
if gw_key:
    lines.append(f"MAGPIE_GW_USAGE_KEY={gw_key}")
# v20 E4 D5：容器用户密码——values credentials.dev_password 固定下发（否则 10-base 每次随机生成）
_dev_pw = g('credentials', 'dev_password')
if _dev_pw:
    lines.append(f"DEV_PASSWORD={_dev_pw}")
# v20 E4 D5：gw 面板 web key——/magpie/?k= 卡片渲染（gen-services-md / gen-homepage-yaml 兜底 env）
_mweb = g('credentials', 'magpie_web_key')
if _mweb:
    lines.append(f"MAGPIE_WEB_KEY={_mweb}")
# v20 D2/E4：面板基址——gw 模式（非回环 url）= gw url；兼容模式 = 旧 caddy 同 netns 入口
_loopback = ("", "http://127.0.0.1:3425", "http://localhost:3425")
lines.append(f"MAGPIE_PANEL_BASE={gw_url if gw_url and gw_url not in _loopback else 'https://127.0.0.1:8000'}")

open(sys.argv[2], 'w').write(
    f"# 由 detect-env.sh 于 {__import__('datetime').datetime.now().astimezone().isoformat(timespec='seconds')}"
    f" 从 deploy-state.yaml 生成（勿手改）\n" + "\n".join(lines) + "\n")
print(f"[detect-env] 配置源：deploy-state.yaml → 已渲染 {sys.argv[2]}")
print(f"[detect-env] WEB_PORT={web}  PUBLIC_URL={pub}")
print(f"[detect-env] 开关 dsh={b('services','dsh', d='1')} magpie={b('services','magpie', d='1')} tailscale={b('services','tailscale', d='1')}")
PY
