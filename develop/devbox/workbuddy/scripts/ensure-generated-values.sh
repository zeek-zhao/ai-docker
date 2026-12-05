#!/usr/bin/env bash
# =============================================================================
# ensure-generated-values.sh —— 汇总运行时凭证到 values.generated.yaml（600，不入库）
# 分支：deploy/workbuddy · 方案 E
#
# 背景：portal/server.js 与 entrypoint 已实现"配置优先→缺失随机→持久化(/var/lib/devbox)→
#       交互询问→STRICT_SECRETS 拒绝"的生成语义；本脚本【不改变该语义】，只把分散在各处的
#       最终生效值汇总成一份 values.generated.yaml，供备份与审计读取（单一汇总视图）。
#
# 值来源（优先级由高到低）：
#   1) values.yaml 已有值（用户显式配置，直接复用）
#   2) portal 持久化文件 /var/lib/devbox/<name>（重启不变）
#   3) 环境变量（PORTAL_PASSWORD/SHARECODE/VLESS_UUID/SESSION_SECRET/MAGPIE_GATEWAY_KEY）
#   4) 以上都没有 → openssl 随机生成并写入 /var/lib/devbox/<name> 持久化
#
# 用法：./scripts/ensure-generated-values.sh [--check]
# 产物：solutions/devbox/config/values.generated.yaml (0600, dev:dev 若可)
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../../.. && pwd)"
CFG_DIR="$REPO_ROOT/solutions/devbox/config"
VALUES="${WB_VALUES:-$CFG_DIR/values.yaml}"
GEN="$CFG_DIR/values.generated.yaml"
PERSIST_DIR="${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}"
CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

mkdir -p "$PERSIST_DIR"
chmod 700 "$PERSIST_DIR" 2>/dev/null || true

# 读取辅助：values.yaml 字段（不打印）
get_from_values() {
  python3 - "$VALUES" "$1" <<'PY'
import sys,yaml
try:
    d=yaml.safe_load(open(sys.argv[1])) or {}
    key=sys.argv[2].split('.')
    for k in key:
        d=(d or {}).get(k,{}) if isinstance(d,dict) else {}
    print(d if isinstance(d,str) else '')
except Exception:
    print('')
PY
}
# 取一个凭证：values 已有 → 持久化 → 环境变量 → 随机并持久化
resolve() {
  local key_path="$1" persist_name="$2" env_name="$3" gen_kind="$4" val=""
  val="$(get_from_values "$key_path")"
  [ -n "$val" ] && { printf '%s' "$val"; return; }
  [ -s "$PERSIST_DIR/$persist_name" ] && { val="$(cat "$PERSIST_DIR/$persist_name")"; }
  [ -z "$val" ] && val="${!env_name:-}"
  if [ -z "$val" ]; then
    case "$gen_kind" in
      password) val="$(openssl rand -base64 18 2>/dev/null | tr -d '/+=')" ;;
      sharecode) val="$(openssl rand -hex 5 2>/dev/null | tr 'a-f' 'A-F')" ;;   # 10 位大写 hex
      gatewaykey) val="$(openssl rand -hex 8 2>/dev/null)" ;;
      uuid) val="$(cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen 2>/dev/null)" ;;
      sessionsecret) val="$(openssl rand -hex 32 2>/dev/null)" ;;
      *) val="$(openssl rand -hex 16 2>/dev/null)" ;;
    esac
    printf '%s' "$val" > "$PERSIST_DIR/$persist_name"
    chmod 600 "$PERSIST_DIR/$persist_name" 2>/dev/null || true
    echo "[gen] 已随机生成并持久化 $persist_name" >&2
  fi
  printf '%s' "$val"
}

PORTAL_PASSWORD="$(resolve 'portal.password' 'portal-password' 'PORTAL_PASSWORD' 'password')"
SHARECODE="$(resolve 'gateway.sharecode' 'sharecode' 'SHARECODE' 'sharecode')"
MAGPIE_GATEWAY_KEY="$(resolve 'magpie.gatewayKey' 'magpie-gateway-key' 'MAGPIE_GATEWAY_KEY' 'gatewaykey')"
VLESS_UUID="$(resolve 'vpn.uuid' 'vless-uuid' 'VLESS_UUID' 'uuid')"
PORTAL_SESSION_SECRET="$(resolve 'session.secret' 'secret' 'SESSION_SECRET' 'sessionsecret')"
# Magpie web key 由 entrypoint 的 _ensure_magpie_key 管理，读其持久化文件（无则留空）
MAGPIE_WEB_KEY=""
[ -s "$PERSIST_DIR/magpie-web-key" ] && MAGPIE_WEB_KEY="$(cat "$PERSIST_DIR/magpie-web-key")"

if [ "$CHECK_ONLY" = "1" ]; then
  echo "[gen] --check：将生成 $GEN（当前不落盘）"
  echo "[gen] 字段：portal.password / gateway.sharecode / magpie.gatewayKey / vpn.uuid / session.secret / magpie.webKey"
  exit 0
fi

umask 077
cat > "$GEN" <<EOF
# 运行时生成凭证汇总（0600，不入库）。单一事实源仍是 values.yaml；本文件仅为备份/审计视图。
# 生成规则：配置优先，缺失才随机（见 ensure-generated-values.sh）。真实值不得写进任何文档/提交。
portal:
  password: "$PORTAL_PASSWORD"
gateway:
  sharecode: "$SHARECODE"
magpie:
  gatewayKey: "$MAGPIE_GATEWAY_KEY"
  webKey: "$MAGPIE_WEB_KEY"
vpn:
  uuid: "$VLESS_UUID"
session:
  secret: "$PORTAL_SESSION_SECRET"
EOF
chmod 600 "$GEN"
# 属主尽量交 dev（与 values.yaml 一致）
if id dev >/dev/null 2>&1; then chown dev:dev "$GEN" 2>/dev/null || true; fi
echo "[gen] 已生成 $GEN (0600)：portal.password / sharecode / magpie.gatewayKey / webKey / vpn.uuid / session.secret"
