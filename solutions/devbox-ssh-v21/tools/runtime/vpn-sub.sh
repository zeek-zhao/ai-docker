#!/usr/bin/env bash
# 代码目录：solutions/devbox/tools/runtime/vpn-sub.sh
# 分支：deploy/workbuddy
# 用途：本地 VPN 订阅输出（vless/clash/singbox 三格式 + SERVICES.md 段）
# =============================================================================
# vpn-sub.sh —— 本地 VPN 订阅输出（W4-3）
# 读 /run/devbox/xray/status.json 与 /run/wb-config/values.yaml 的 vpn.*，
# 复用 portal/lib/subscription.js（镜像内 /opt/devbox/subscription.js）生成三格式，
# 输出 /run/devbox/vpn-sub/{vless.txt,clash.yaml,singbox.json}（权限 600），
# 并在 SERVICES.md 追加「VPN（本地）」段。
# 参数：--host <addr> --port <n> --tls 0|1（默认 host=ip route src, port=$WEB_PORT, tls=0）
# =============================================================================
set -uo pipefail
RUN_DIR="${RUN_DIR:-/run/devbox}"
SUB_DIR="$RUN_DIR/vpn-sub"
SUMMARY="$RUN_DIR/SERVICES.md"
STATUS="$RUN_DIR/xray/status.json"
VALUES="/run/wb-config/values.yaml"
SUBMOD="/usr/local/share/devbox/tools/runtime/subscription.js"   # 与 develop/devbox/workbuddy/portal/lib/subscription.js 同源同步（v10 D9 归位 runtime/）
NODE_BIN="$(ls -d /opt/nvm/versions/node/*/bin 2>/dev/null | head -1)"

HOST="$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')"
HOST="${HOST:-127.0.0.1}"
PORT="${WEB_PORT:-8000}"
TLS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --host) HOST="$2"; shift 2;;
    --port) PORT="$2"; shift 2;;
    --tls) TLS="$2"; shift 2;;
    *) echo "[vpn-sub] 未知参数 $1" >&2; shift;;
  esac
done
case "$TLS" in 1|true) TLS_JS=true;; *) TLS_JS=false;; esac

UUID="$(grep -oE '"uuid"[[:space:]]*:[[:space:]]*"[^"]+"' "$STATUS" 2>/dev/null | head -1 | sed 's/.*"\([^"]*\)"$/\1/')"
VPATH="$(grep -oE '"path"[[:space:]]*:[[:space:]]*"[^"]+"' "$STATUS" 2>/dev/null | head -1 | sed 's/.*"\([^"]*\)"$/\1/')"
# 凭证兜底链（v8 R1）：status.json > /var/lib/devbox 持久化 > values.yaml。
# 不再硬编码 UUID、不再自行 openssl 生成——缺失即报错，凭证必须由配置或凭证库落位。
[ -n "$UUID" ] || UUID="$(cat /var/lib/devbox/vless-uuid 2>/dev/null || true)"
[ -n "$UUID" ] || UUID="$(sed -nE 's/^[[:space:]]*uuid:[[:space:]]*"?([^"#]+)"?.*/\1/p' "$VALUES" 2>/dev/null | head -1 | xargs)"
[ -n "$VPATH" ] || VPATH="$(sed -nE 's/^[[:space:]]*path:[[:space:]]*"?([^"#]+)"?.*/\1/p' "$VALUES" 2>/dev/null | head -1 | xargs)"
VPATH="${VPATH:-/vless}"
if [ -z "$UUID" ]; then
  echo "[vpn-sub] 错误：未找到 vpn.uuid（status.json / /var/lib/devbox/vless-uuid / values.yaml 均无），拒绝生成含占位 UUID 的订阅" >&2
  exit 1
fi
SHARE="$(sed -nE 's/^[[:space:]]*sharecode:[[:space:]]*"?([^"#]+)"?.*/\1/p' "$VALUES" 2>/dev/null | head -1 | xargs)"
[ -n "$SHARE" ] || SHARE="$(grep -oE 'sharecode=[A-Za-z0-9]+' "$RUN_DIR/dsh/url.txt" 2>/dev/null | head -1 | cut -d= -f2)"

if [ ! -f "$SUBMOD" ] || [ -z "$NODE_BIN" ]; then
  echo "[vpn-sub] 缺少 $SUBMOD 或 node，跳过本地订阅输出" >&2
  exit 0
fi
mkdir -p "$SUB_DIR"
PATH="$NODE_BIN:$PATH" node - "$SUBMOD" "$HOST" "$PORT" "$TLS_JS" "$UUID" "$VPATH" "$SHARE" "$SUB_DIR" <<'NODE'
const [mod, host, port, tls, uuid, vpath, share, outDir] = process.argv.slice(2);
const fs = require('fs');
const { buildVless, buildClash, buildSingbox } = require(mod);
// N4：本地无 L1 网关时 SHARE 为空——不拼空 ?sharecode=，避免 ws path 带空 query 导致 Caddy 路由不匹配。
const sc = share ? '?sharecode=' + share : '';
const wsPath = '/vws' + sc;
const xhttpPath = vpath + '/' + sc;
const base = { host, port: Number(port), tls: tls === 'true', uuid, sharecode: share };
// 本地订阅启用 W7 规则修正（alipay 去重 + singbox 补 7 差集）；workbuddy 公网订阅不传此参数，保持基线字节（BAT-06）。
fs.writeFileSync(outDir + '/vless.txt', buildVless({ ...base, path: wsPath, transport: 'ws' }) + '\n', { mode: 0o600 });
fs.writeFileSync(outDir + '/clash.yaml', buildClash({ ...base, wsPath, xhttpPath, cleanRules: true }), { mode: 0o600 });
fs.writeFileSync(outDir + '/singbox.json', buildSingbox({ ...base, wsPath, cleanRules: true }), { mode: 0o600 });
console.log('[vpn-sub] 已生成 vless.txt/clash.yaml/singbox.json');
NODE
chmod 600 "$SUB_DIR"/* 2>/dev/null || true

# 追加「VPN（本地）」段到 SERVICES.md（幂等：先删旧段）
if [ -f "$SUMMARY" ]; then
  # 幂等：删除旧的「VPN（本地）」段（从该标题到下一个 ## 标题前），保留其余内容
  if grep -q '^## VPN（本地）' "$SUMMARY" 2>/dev/null; then
    awk 'BEGIN{skip=0} /^## VPN（本地）/{skip=1;next} /^## /{skip=0} !skip{print}' "$SUMMARY" > "$SUMMARY.tmp" && mv "$SUMMARY.tmp" "$SUMMARY"
  fi
  SCHEME=$([ "$TLS_JS" = "true" ] && echo https || echo http)
  {
    echo "## VPN（本地）"
    echo "- 本地订阅（tls=${TLS}，port=${PORT}）："
    echo "  - vless：\`$SUB_DIR/vless.txt\`"
    echo "  - clash：\`$SUB_DIR/clash.yaml\`"
    echo "  - singbox：\`$SUB_DIR/singbox.json\`"
    echo "- 访问入口：\`${SCHEME}://${HOST}:${PORT}/\`"
  } >> "$SUMMARY"
  chmod 600 "$SUMMARY" 2>/dev/null || true
fi
