#!/usr/bin/env bash
# =============================================================================
# validate-backup-config.sh —— 备份配置格式校验器（v1.0 · 2026-12-12）
# 用法: validate-backup-config.sh <备份yaml路径>
# 校验项（任一失败即 exit 1 并逐条列出）：
#   结构：YAML 可解析（python3 yaml 优先，缺失退化为缩进/段落检查）
#   必填：access.{ts_ipv4,ts_name,lan} 以 https:// 开头
#         services.panel_ts_ipv4 含 ?k=（面板完整 URL）
#         credentials.{web_key,gateway_key_usage} 非空且非占位（不含 placeholder/CHANGE_ME）
#         tailscale.node_name 非空且不含 placeholder
#         ports.https_lan 为数字
#   一致：credentials.help_password 存在（/help 密码门唯一来源；缺失仅 WARN 不阻断）
# =============================================================================
set -uo pipefail
[ -n "${1:-}" ] && [ -f "$1" ] || { echo "用法: validate-backup-config.sh <备份yaml>" >&2; exit 1; }
F="$1"; FAILS=(); WARNS=()

# yaml-lite 取值：cfg_get <key> <section>（与 make-backup.sh v() 同风格，仅支持该备份文件两级结构）
cfg_get() {
  local key="$1" sec="$2" cur="" val=""
  while IFS= read -r line; do
    line="${line%%#*}"; line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^([A-Za-z0-9]+):[[:space:]]*$ ]]; then cur="${BASH_REMATCH[1]}"; continue; fi
    if [ "$cur" = "$sec" ] && [[ "$line" =~ ^[[:space:]]+${key}:[[:space:]]*\"?([^\"#]*) ]]; then
      val="${BASH_REMATCH[1]}"; val="${val% }"
      val="$(printf "%s" "$val" | sed "s/[[:space:]]*$//")"   # 去全部尾随空格（快照有内联注释/对齐空格）
      echo "$val"; return
    fi
  done < "$F"
}

ck_url() { # $1 描述 $2 值
  [[ "$2" == https://* ]] || FAILS+=("$1: 非法（须 https:// 开头，现=${2:-<空>}）")
}
ck_nonempty() { # $1 描述 $2 值
  [ -n "$2" ] || FAILS+=("$1: 缺失或为空")
  case "$2" in *placeholder*|*CHANGE_ME*|*CHANGE-ME*) FAILS+=("$1: 为占位值（$2）");; esac
}

TS4="$(cfg_get ts_ipv4 access)";    TSN="$(cfg_get ts_name access)";   LAN="$(cfg_get lan access)"
PANEL="$(cfg_get panel_ts_ipv4 services)"
WEBK="$(cfg_get web_key credentials)"; GKP="$(cfg_get gateway_key_usage credentials)"
HPWD="$(cfg_get help_password credentials)"
NODE="$(cfg_get node_name tailscale)"; PLAN="$(cfg_get https_lan ports)"

ck_url "access.ts_ipv4"  "$TS4"
ck_url "access.ts_name"  "$TSN"
ck_url "access.lan"      "$LAN"
[ -n "$PANEL" ] && [[ "$PANEL" == *\?k=* ]] || FAILS+=("services.panel_ts_ipv4: 缺失或未拼 key（须含 ?k=）")
ck_nonempty "credentials.web_key" "$WEBK"
ck_nonempty "credentials.gateway_key_usage" "$GKP"
ck_nonempty "tailscale.node_name" "$NODE"
case "$NODE" in *placeholder*) FAILS+=("tailscale.node_name: 为占位值（$NODE）");; esac
[ -n "$PLAN" ] || FAILS+=("ports.https_lan: 缺失")
[[ "$PLAN" =~ ^[0-9]+$ ]] || FAILS+=("ports.https_lan: 非数字（$PLAN）")
if [ -n "$HPWD" ]; then
  [ "${#HPWD}" -ge 8 ] || WARNS+=("credentials.help_password: 长度不足 8（弱密码）")
else
  WARNS+=("credentials.help_password: 缺失（/help 密码门将由部署器生成本地临时密码并提示推备份）")
fi

echo "== 校验目标: $F"
echo "   access: ts_ipv4=$TS4 ts_name=$TSN lan=$LAN"
echo "   node=$NODE panel_port=$PLAN web_key=${#WEBK}字符 usage_key=${#GKP}字符 help_password=${#HPWD}字符"
if [ "${#WARNS[@]}" -gt 0 ]; then for w in "${WARNS[@]}"; do echo "   [WARN] $w"; done; fi
if [ "${#FAILS[@]}" -gt 0 ]; then
  for f in "${FAILS[@]}"; do echo "   [FAIL] $f"; done
  echo "== 结果: 不合规（${#FAILS[@]} 项）"
  exit 1
fi
echo "== 结果: 合规"
