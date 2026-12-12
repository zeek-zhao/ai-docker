#!/usr/bin/env bash
# vpn-sub.sh —— 本地 VPN 订阅三格式生成（v4 重构重建；调用 subscription.js 纯函数）
# 用法：WEB_PORT=8000 vpn-sub.sh --port 8000 --tls 0 [--host <LAN_IP>] [--out /run/devbox/vpn-sub]
# 输出：$OUT/{vless.txt,clash.yaml,singbox.json}（VP3 断言口径）
# 依赖：status.json（uuid/path 读取，不重新解析第二套值）；node（subscription.js 运行时）
set -euo pipefail
PORT="${WEB_PORT:-8000}"; TLS=0; HOST_ARG=""; OUT=/run/devbox/vpn-sub
while [ $# -gt 0 ]; do
  case "$1" in
    --port) PORT="$2"; shift 2;;
    --tls) TLS="$2"; shift 2;;
    --host) HOST_ARG="$2"; shift 2;;
    --out) OUT="$2"; shift 2;;
    *) shift;;
  esac
done
STATUS=/run/devbox/xray/status.json
[ -f "$STATUS" ] || { echo "[vpn-sub] 无 $STATUS（ENABLE_VPN=0 环境）"; exit 1; }
command -v node >/dev/null || { echo "[vpn-sub] 无 node"; exit 1; }
UUID=$(python3 -c 'import json;print(json.load(open("'"$STATUS"'"))["uuid"])')
VPATH=$(python3 -c 'import json;print(json.load(open("'"$STATUS"'"))["path"])')
HOST="${HOST_ARG:-${LAN_IP:-127.0.0.1}}"
mkdir -p "$OUT"
node - "$OUT" "$UUID" "$VPATH" "$HOST" "$PORT" "$TLS" <<'NODE'
const { buildVless, buildClash, buildSingbox } = require('/usr/local/share/devbox/tools/runtime/subscription.js');
const [out, uuid, path, host, port, tls] = process.argv.slice(2);
const fs = require('fs');
const p = Number(port), t = tls === '1';
fs.writeFileSync(out + '/vless.txt', buildVless({ host, port: p, tls: t, uuid, path }) + '\n');
fs.writeFileSync(out + '/clash.yaml', buildClash({ host, port: p, tls: t, uuid, wsPath: path, xhttpPath: path, cleanRules: true }));
fs.writeFileSync(out + '/singbox.json', buildSingbox({ host, port: p, tls: t, uuid, wsPath: path, cleanRules: true }));
NODE
echo "[vpn-sub] 三格式已生成 → $OUT（host=$HOST port=$PORT tls=$TLS）"
