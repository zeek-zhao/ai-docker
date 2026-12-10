#!/usr/bin/env bash
# =============================================================================
# ensure-generated-values.sh —— 汇总运行时凭证到 values.generated.yaml（600，不入库）
# 分支：deploy/workbuddy · 方案 E / v8 R1（凭证分场景）
#
# 口径（v8 §1 覆盖 v7）：按 DEVBOX_PROFILE 分场景，缺配置时——
#   · workbuddy：自动生成 6 项凭证 → 持久化(/var/lib/devbox, 600) → 汇总到本文件 →
#                触发 backup-values.sh 推 <sharecode>.yaml；已存在则复用，重启不变。
#   · local：交互询问[1/2] / 非交互默认随机；STRICT_SECRETS=1 直接报错退出。
# 值来源优先级：values.yaml 显式值 > 持久化文件 > 环境变量 > 按场景生成。
# 自签 TLS 证书运行时生成，不纳入本凭证管理。
#
# 生成/判断逻辑下沉到共享库 solutions/devbox/tools/runtime/credentials-lib.sh，
# 与容器内 entrypoint.d/10-base.sh、50-magpie.sh 共用同一套口径，避免两处漂移。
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
CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

# shellcheck source=/dev/null
. "$REPO_ROOT/solutions/devbox/tools/runtime/credentials-lib.sh"

# 读取辅助：values.yaml 字段（不打印；取不到输出空）
get_from_values() {
  python3 - "$VALUES" "$1" <<'PY'
import sys
try:
    import yaml
    d = yaml.safe_load(open(sys.argv[1])) or {}
    key = sys.argv[2].split('.')
    for k in key:
        d = (d or {}).get(k, {}) if isinstance(d, dict) else {}
    print(d if isinstance(d, str) else '')
except Exception:
    print('')
PY
}

# 取一项：values.yaml 显式值优先；否则交给共享库按场景 resolve（含持久化/生成/询问）
# 参数：key_path persist_name kind env_name display
resolve_one() {
  local key_path="$1" persist_name="$2" kind="$3" env_name="$4" display="$5" val=""
  val="$(get_from_values "$key_path")"
  if [ -n "$val" ]; then
    printf '%s' "$val"
    return 0
  fi
  # 环境变量值透传给共享库（作为最高优先的显式配置）
  local env_val="${!env_name:-}"
  ensure_credential "$persist_name" "$kind" "$env_val" "$display"
}

# ---------- 场景口径函数 ----------
# 两函数共用 resolve_one（凭证库内部按 DEVBOX_PROFILE 决定"自动生成 or 询问/STRICT"），
# 差异仅在：workbuddy 生成汇总后触发异地备份；local 只落盘不备份。
gen_for_workbuddy() {
  DEVBOX_PROFILE="workbuddy"
  _collect_values
  if [ "$CHECK_ONLY" = "0" ]; then
    _maybe_backup
  fi
}

gen_for_local() {
  DEVBOX_PROFILE="${DEVBOX_PROFILE:-local}"
  _collect_values
}

_collect_values() {
  PORTAL_PASSWORD="$(resolve_one 'portal.password'   'portal-password'     password      PORTAL_PASSWORD  'portal.password（门户登录密码）')"
  SHARECODE="$(resolve_one         'gateway.sharecode' 'sharecode'          sharecode     SHARECODE        'gateway.sharecode（分享码）')"
  MAGPIE_GATEWAY_KEY="$(resolve_one 'magpie.gatewayKey' 'magpie-gateway-key' gatewaykey    MAGPIE_GATEWAY_KEY 'magpie.gatewayKey')"
  MAGPIE_WEB_KEY="$(resolve_one    'magpie.webKey'     'magpie-web-key'     webkey        MAGPIE_WEB_KEY   'magpie.webKey')"
  VLESS_UUID="$(resolve_one        'vpn.uuid'          'vless-uuid'         uuid          VLESS_UUID       'vpn.uuid')"
  PORTAL_SESSION_SECRET="$(resolve_one 'session.secret' 'secret'            sessionsecret SESSION_SECRET   'session.secret')"
  # v10 C4（§7.4）：Tailscale 机器名纳入汇总——写入 values.generated.yaml 随备份走（备份仍 <sharecode>.yaml，不新增文件）
  TAILSCALE_HOSTNAME="$(resolve_one 'devbox.tailscale.hostname' 'tailscale-hostname' hostname TAILSCALE_HOSTNAME 'devbox.tailscale.hostname（TS 机器名）')"

  if [ "$CHECK_ONLY" = "1" ]; then
    echo "[gen] --check：将生成 $GEN（当前不落盘）；场景=$(cred_profile)"
    echo "[gen] 字段：portal.password / gateway.sharecode / magpie.gatewayKey / magpie.webKey / vpn.uuid / session.secret / devbox.tailscale.hostname"
    return 0
  fi

  umask 077
  cat > "$GEN" <<EOF
# 运行时生成凭证汇总（0600，不入库）。单一事实源仍是 values.yaml；本文件仅为备份/审计视图。
# 生成规则：配置优先，缺失才按场景生成（见 credentials-lib.sh / ensure-generated-values.sh）。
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
devbox:
  tailscale:
    hostname: "$TAILSCALE_HOSTNAME"
EOF
  chmod 600 "$GEN"
  if id dev >/dev/null 2>&1; then chown dev:dev "$GEN" 2>/dev/null || true; fi
  echo "[gen] 已生成 $GEN (0600)：场景=$(cred_profile)：portal.password / sharecode / magpie.gatewayKey / webKey / vpn.uuid / session.secret"
}

# workbuddy 生成后触发备份（推 <sharecode>.yaml 到私有 backup 仓）。
# 备份失败不阻断主流程（异地备份属尽力而为），但明确告警；--check/无 token 环境跳过。
_maybe_backup() {
  if [ "${WB_SKIP_BACKUP:-0}" = "1" ]; then
    echo "[gen] WB_SKIP_BACKUP=1，跳过自动备份"
    return 0
  fi
  if [ ! -x ./scripts/backup-values.sh ]; then
    echo "[gen] 警告：缺少 backup-values.sh，跳过自动备份" >&2
    return 0
  fi
  if SHARECODE="$SHARECODE" ./scripts/backup-values.sh >/dev/null 2>&1; then
    echo "[gen] 已触发备份：<sharecode>.yaml → backup 仓"
  else
    echo "[gen] 警告：自动备份失败（无 token/网络不通？），请稍后手工执行 backup-values.sh" >&2
  fi
}

# ---------- 入口：按 DEVBOX_PROFILE 分派 ----------
# 注意：容器内的凭证由 entrypoint.d/* 自行按场景处理；本脚本是宿主侧汇总视图，
# 显式以 WORKBUDDY_MODE 或 profile 决定口径（默认跟随 DEVBOX_PROFILE=workbuddy）。
case "${DEVBOX_PROFILE:-workbuddy}" in
  workbuddy) gen_for_workbuddy ;;
  local)     gen_for_local ;;
  *)         gen_for_local ;;
esac
