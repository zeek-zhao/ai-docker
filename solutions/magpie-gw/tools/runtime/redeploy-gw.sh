#!/usr/bin/env bash
# =============================================================================
# 【v23 废弃标注 2026-12-15】v23 两容器形态废弃本文件，网关由 devbox-gw 镜像承担
# （决议 D5，docs/tasks/网关化设计决议-20261215.md）：本脚本面向旧三容器栈
# upgrade/reset（容器名三件套 magpie-gw-ts/magpie-gw/magpie-gw-caddy）；
# 目标态栈生命周期走 installer-lib（升级/回滚/快照）。
# 历史保留不删除，GW-6 真机切换验收后统一清理（或随两容器形态改造）。
# =============================================================================
# =============================================================================
# redeploy-gw.sh —— magpie-gw 一键删除部署脚本（v1.0 · 2026-12-12）
# 独立域：只管理 magpie-gw 栈自身，与 DevBox/DSH 无关。
# 配置唯一源 = 备份仓快照（tools/ops/fetch-config.sh 拉取）；格式校验通过才采用，
# 不合规自动回退「以现网 state 重新生成」。
# 用法:
#   redeploy-gw.sh upgrade [--config backup|fresh] [--yes]  # 升级档：只重建 magpie 应用容器（caddy/ts 不动）
#   redeploy-gw.sh reset   [--config backup|fresh] [--keep-volumes] [--yes] # 重建档：全删重建（容器+卷；TS 身份刷新）
# 选项:
#   --config backup  从备份仓拉最新快照校验通过后套用（默认）
#   --config fresh   忽略备份，直接以现网 deploy/deploy-state.yaml 重建
#   --keep-volumes   reset 时不删数据卷（默认连卷删除，TS 身份/网关数据刷新）
#   --yes            跳过 reset 前确认
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/../.."   # 方案根
HERE="$PWD"
STATE="deploy/deploy-state.yaml"
FETCH="tools/ops/fetch-config.sh"
VALIDATE="tools/ops/validate-backup-config.sh"
GENHELP="tools/runtime/gen-help.sh"
VERIFY="tools/runtime/verify.sh"

MODE="$1"; [ -n "$MODE" ] || { echo "用法: redeploy-gw.sh <upgrade|reset> [--config backup|fresh] [--keep-volumes] [--yes]" >&2; exit 1; }
case "$MODE" in upgrade|reset) shift ;; *) echo "未知模式: $MODE（upgrade|reset）" >&2; exit 1 ;; esac
CFG_MODE=backup; KEEP_VOL=0; ASSUME_YES=0
while [ $# -gt 0 ]; do
  case "$1" in
    --config) CFG_MODE="$2"; shift 2 ;;
    --keep-volumes) KEEP_VOL=1; shift ;;
    --yes) ASSUME_YES=1; shift ;;
    *) echo "未知选项: $1" >&2; exit 1 ;;
  esac
done
[ -f "$STATE" ] || { echo "[FATAL] 缺少 $STATE（先完成一次部署）" >&2; exit 1; }

# ── state 字段读取（与 deploy-up.sh 同款 yaml-lite）────────────────────────
state_get2(){ local sec="$1" key="$2" cur="" line
  while IFS= read -r line; do line="${line%%#*}"; line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^([A-Za-z0-9]+):[[:space:]]*$ ]]; then cur="${BASH_REMATCH[1]}"; continue; fi
    if [ "$cur" = "$sec" ] && [[ "$line" =~ ^[[:space:]]+${key}:[[:space:]]*\"?([^\"#]*) ]]; then
      v="${BASH_REMATCH[1]}"; v="${v% }"; v="$(printf "%s" "$v" | sed "s/[[:space:]]*$//")"; echo "$v"; return
    fi
  done < "$STATE"; }
bk_get(){ local f="$1" sec="$2" key="$3" cur="" line v
  while IFS= read -r line; do line="${line%%#*}"; line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^([A-Za-z0-9]+):[[:space:]]*$ ]]; then cur="${BASH_REMATCH[1]}"; continue; fi
    if [ "$cur" = "$sec" ] && [[ "$line" =~ ^[[:space:]]+${key}:[[:space:]]*\"?([^\"#]*) ]]; then
      v="${BASH_REMATCH[1]}"; v="${v% }"; v="$(printf "%s" "$v" | sed "s/[[:space:]]*$//")"; echo "$v"; return
    fi
  done < "$f"; }

now(){ date +%Y-%m-%dT%H:%M:%S%z; }

# ── restore-state：备份快照反渲回 deploy/deploy-state.yaml（安全字段保留现值）────
# 覆盖：access 三地址 / panel / web_key / gateway_key_* / ts node_name
# 保留（现网续用）：ts authkey / magpie.channel / redact / providers / images 段
restore_state(){ local B="$1" authkey channel redact providers
  authkey=$(state_get2 tailscale authkey)
  channel=$(state_get2 magpie channel); channel="${channel:-stable}"
  redact=$(state_get2 magpie redact)
  providers=$(awk '/^providers:/{f=1;print;next} f&&/^[^[:space:]]/{exit} f{print}' "$STATE")
  providers="${providers:-$(printf 'providers: {}\n')}"
  images_blk=$(awk '/^images:/{f=1} f{print}' "$STATE")
  services_blk=$(awk '/^services:/{f=1;print;next} f&&/^[^[:space:]]/{exit} f{print}' "$B")
  local TS4 TSN LAN PANEL WK KU KD KN
  TS4=$(bk_get "$B" access ts_ipv4); TSN=$(bk_get "$B" access ts_name)
  LAN=$(bk_get "$B" access lan);     PANEL=$(bk_get "$B" services panel_ts_ipv4)
  WK=$(bk_get "$B" credentials web_key); KU=$(bk_get "$B" credentials gateway_key_usage)
  KD=$(bk_get "$B" credentials gateway_key_deploy); KN=$(bk_get "$B" credentials gateway_key_dev)
  [ -n "$TS4" ] && [ -n "$TSN" ] && [ -n "$WK" ] && [ -n "$KU" ] || { echo "restore: 备份缺必填字段" >&2; return 1; }
  cat > "$STATE" <<EOF
# deploy/deploy-state.yaml —— 本机真实部署清单（600 · 不入库 · 敏感）
# 由 redeploy-gw.sh 从备份快照反渲生成（$(now)）；安全字段（authkey/channel/redact/providers/images）保留现网值
meta:
  host: $(hostname -s 2>/dev/null || echo svr146)
  lan: $(hostname -I 2>/dev/null | awk '{print $1}')
  updated: "$(now)"
  source: backup-snapshot
access:
  ts_ipv4: "${TS4}"
  ts_name: "${TSN}"
  lan: "${LAN}"
tailscale:
  node_name: "$(bk_get "$B" tailscale node_name)"
  authkey: "${authkey}"
magpie:
  channel: "${channel}"
  redact: ${redact:-true}
credentials:
  web_key: "${WK}"
  gateway_key_usage: "${KU}"
  gateway_key_deploy: "${KD}"
  gateway_key_dev: "${KN}"
${services_blk}
${providers}
${images_blk}
EOF
  chmod 600 "$STATE"
}

# ── 配置准备（唯一源链，v20-P2 一份化：deploy/config.yaml 软链入口）────────
prepare_config(){
  _RD="$(cd "$(dirname "$0")" && pwd)"   # tools/
  source "$_RD/../../../../common/config-lib.sh" 2>/dev/null || \
    source "$_RD/../../../common/config-lib.sh" 2>/dev/null || \
    source /kit/common/config-lib.sh 2>/dev/null || true
  if [ "$CFG_MODE" = backup ]; then
    echo "[1/4] 配置源=备份仓快照：拉取最新 → 格式校验（快照直落 config.yaml，v20-P2 一份化）"
    if "$FETCH" >/dev/null 2>&1 && "$VALIDATE" "$(cfg_resolve 2>/dev/null || echo deploy/remote-config.yaml)" >/dev/null 2>&1; then
      echo "      快照校验通过 → config.yaml 已更新为快照内容（help_password 保留现网值）"
      "$GENHELP" >/dev/null 2>&1 || true
    else
      echo "      快照缺失或校验不通过 → 回退 fresh（以现网 config 重建）"
      CFG_MODE=fresh
    fi
  fi
  if [ "$CFG_MODE" = fresh ]; then
    echo "[1/4] 配置源=现网 config（fresh 重建）"
    if [ -n "$(cfg_resolve 2>/dev/null || true)" ]; then
      "$GENHELP" >/dev/null 2>&1 && echo "      help 页已按现有 config 刷新"
    else
      echo "      （无 config：help 页维持现网内容；跑 tools/ops/make-backup.sh 固化唯一源）"
    fi
  fi
}

# ── reset 档确认 ──────────────────────────────────────────────────────────
if [ "$MODE" = reset ] && [ "$ASSUME_YES" != 1 ]; then
  echo "即将【全删重建】magpie-gw 栈：容器全部删除$( [ "$KEEP_VOL" = 1 ] && echo '（卷保留）' || echo '，数据卷一并删除（TS 身份/网关数据刷新）')"
  printf '确认继续？输入 yes：'; read -r ANS
  [ "$ANS" = "yes" ] || { echo "已取消"; exit 0; }
fi

prepare_config || { echo "[FATAL] 配置准备失败" >&2; exit 1; }

if [ "$MODE" = upgrade ]; then
  echo "[2/4] 升级档：只重建 magpie 应用容器（caddy/ts 不动）"
  bash deploy/deploy-up.sh up -d --force-recreate magpie || { echo "[FATAL] magpie 重建失败" >&2; exit 1; }
else
  echo "[2/4] 重建档：down 全栈$([ "$KEEP_VOL" = 1 ] && echo '（保留卷）' || echo '并删除卷')"
  if [ "$KEEP_VOL" = 1 ]; then
    docker compose -f docker-compose.yml --env-file deploy/.env down --remove-orphans || true
  else
    docker compose -f docker-compose.yml --env-file deploy/.env down --remove-orphans --volumes || true
  fi
  echo "[3/4] 全栈 up --force-recreate"
  bash deploy/deploy-up.sh up -d --force-recreate || { echo "[FATAL] 全栈重建失败" >&2; exit 1; }
fi

echo "[4/4] 自验证（verify-gw all）"
sleep 8   # magpie 就绪缓冲
if "$VERIFY" all; then
  echo "完成：${MODE} 成功，全部验证通过"
else
  echo "注意：${MODE} 完成，但存在验证未过项（检查上方 [FAIL] 行；TS 域名在新身份生效前可能短暂未就绪）"
  exit 2
fi
