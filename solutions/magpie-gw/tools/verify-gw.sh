#!/usr/bin/env bash
# =============================================================================
# verify-gw.sh —— magpie-gw 独立验证脚本（v1.0 · 2026-12-12）
# 只证明 magpie-gw 自身服务对外正常（不依赖、不关联 DevBox/DSH）。
# 唯一配置源：deploy/config.yaml（软链入口；物理 = remote-config.yaml 备份拉取 / local-config.yaml 本地生成）。
# 判据：服务「有输入输出」即通过（页面有内容 / 模型有回复 / MCP 有 capabilities）。
# 用法:
#   verify-gw.sh                # 打印动态 help（端点清单由配置生成）
#   verify-gw.sh all            # 全部验证并汇总 PASS/FAIL
#   verify-gw.sh <reach|panel|gateway|model|mcp|help> [...]
#   选项: --config <yaml>（默认按 cfg_resolve 解析 deploy/config.yaml）
# =============================================================================
set -uo pipefail
GW_DIR="$(cd "$(dirname "$0")/.." && pwd)"   # 方案根
# 一份化（v20-P2）：默认走 common/config-lib.sh 的 cfg_resolve（deploy/config.yaml 软链入口）
# 三级：仓内（方案根/../common）→ 部署目录（部署根/common，kit 复制形态）→ kit 镜像 /kit/common
source "$GW_DIR/../../common/config-lib.sh" 2>/dev/null || \
  source "$GW_DIR/common/config-lib.sh" 2>/dev/null || \
  source /kit/common/config-lib.sh 2>/dev/null || true
cd "$GW_DIR"
CFG="$(cfg_resolve 2>/dev/null || true)"
MODE=all
while [ $# -gt 0 ]; do
  case "$1" in
    --config) CFG="$2"; shift 2 ;;
    all|reach|panel|gateway|model|mcp|help) MODE="$1"; shift ;;
    *) echo "未知参数: $1" >&2; exit 1 ;;
  esac
done
[ -n "$CFG" ] && [ -f "$CFG" ] || { echo "[FATAL] 缺少 deploy/config.yaml（A: bash tools/fetch-config.sh 备份拉取；B: kit install 全新生成）" >&2; exit 1; }

cfg_get() { local key="$1" sec="$2" cur="" val=""
  while IFS= read -r line; do
    line="${line%%#*}"; line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^([A-Za-z0-9]+):[[:space:]]*$ ]]; then cur="${BASH_REMATCH[1]}"; continue; fi
    if [ "$cur" = "$sec" ] && [[ "$line" =~ ^[[:space:]]+${key}:[[:space:]]*\"?([^\"#]*) ]]; then
      val="${BASH_REMATCH[1]}"; val="${val% }"; val="$(printf "%s" "$val" | sed "s/[[:space:]]*$//")"; echo "$val"; return
    fi
  done < "$CFG"
}

TS4="$(cfg_get ts_ipv4 access)";  TSN="$(cfg_get ts_name access)";  LAN="$(cfg_get lan access)"
# v20-P3：TS IPv4 动态解析优先（节点 recreate/IP 变化时快照值滞后 → 000 误报），失败回落快照
_TSH="$(printf '%s' "$TSN" | sed -E 's#^https?://##; s#/.*$##')"
_D4="$(getent hosts "$_TSH" 2>/dev/null | awk '{print $1; exit}')"
# TS 入口口径=Caddyfile :443 站点（TLS internal）；:8000 仅 LAN 站点（host=LAN IP）——
# 用 :8000 打 TS IP 会落 caddy 无匹配兜底（200 空响应），gateway/model/mcp/help 全部误判（2026-12-12 实测踩坑）
[ -n "$_D4" ] && TS4="https://$_D4"
PANEL="$(cfg_get panel_ts_ipv4 services)"; GKEY="$(cfg_get gateway_key_usage credentials)"
HPWD="$(cfg_get help_password credentials)"
HUSER="$(cfg_get help_user credentials)"; [ -n "$HUSER" ] || HUSER=help   # v20-P3 方案二：账号进唯一源
BASE="$TS4"   # 业务探测统一走 TS IPv4 主口径
HPASS=(-u "${HUSER}:${HPWD:-}")
HAVE_PWD=1; [ -n "$HPWD" ] || HAVE_PWD=0

PASS=0; FAIL=0
ok(){  PASS=$((PASS+1)); echo "  [PASS] $1"; }
bad(){ FAIL=$((FAIL+1)); echo "  [FAIL] $1"; }
code(){ curl -sk -o /tmp/vg-body.$$ -w '%{http_code}' --max-time 12 "$@" 2>/dev/null || echo 000; }

# ── 动态 help（端点清单由唯一配置生成）──────────────────────────────────────
if [ "$MODE" = "help" ] && [ "${VERIFY_SUB:-}" != 1 ]; then
  cat <<EOF
magpie-gw 验证脚本（唯一配置源: $CFG）

  配置中的地址与端点：
    IP 直连   $TS4
    主机地址  $LAN
    域名地址  $TSN
    面板(带key) $PANEL
    网关      $BASE/v1（Bearer usage key ${#GKEY} 字符）
    MCP hub   $BASE/mcp/magpie/hub
    help 页   $BASE/help/（Basic: ${HUSER} / ${HPWD:+<备份配置 help_password>}${HPWD:-<缺失，仅测 401>}）

  子命令：
    reach     遍历三地址 × 服务路径可达性（状态码表）
    panel     面板打开且有内容（输入=key URL，输出=200+magpie 标识）
    gateway   /v1/models 列表非空
    model     chat 最小对话有回复
    mcp       initialize 握手返回 capabilities
    help      /help 密码门（无凭据 401 / 带凭据 200+内容）与三地址一致性
    all       全部执行并汇总
EOF
  exit 0
fi

run_one(){ VERIFY_SUB=1 "$0" --config "$CFG" "$1"; }

# ── reach：for 循环遍历 三地址 × 服务路径 ──────────────────────────────────
if [ "$MODE" = "reach" ] || [ "$MODE" = "all" ]; then
  echo "== reach（三地址 × 服务路径）"
  for ADDR in "$TS4" "$LAN" "$TSN"; do
    [ -n "$ADDR" ] || continue
    for P in "/" "/v1/models" "/mcp/magpie/hub" "/help/"; do
      C=$(code "$ADDR$P")
      case "$C" in 2*|3*|401|403) ok "GET $ADDR$P → $C（可达，含认证挑战）";; 000) bad "GET $ADDR$P → $C（无响应）";; *) bad "GET $ADDR$P → $C";; esac
    done
  done
fi

# ── panel：面板 URL（含 key）打开有内容 ────────────────────────────────────
if [ "$MODE" = "panel" ] || [ "$MODE" = "all" ]; then
  echo "== panel"
  TSN_RAW="$(cfg_get ts_name access)"
  # magpie 面板为 cookie 会话型（/?k= → 303 置 cookie → / 返回 SPA），curl 无法完整模拟浏览器会话；
  # 此处判定「面板服务在线」：上游 magpie:3430 存活（303 挑战）+ 经 Caddy 面板路径非 5xx。真实渲染体验归浏览器验收。
  UP=$(docker exec magpie-gw-caddy sh -c "wget -q -O /dev/null -S --timeout=6 \"http://127.0.0.1:3430/?k=$(cfg_get web_key credentials)\" 2>&1 | head -1" | tr -d '\r')
  C=$(code -L "$TSN_RAW/?k=$(cfg_get web_key credentials)")
  if printf '%s' "$UP" | grep -q ' 303 ' && [ "$C" != "000" ] && [ "${C:-9}" -lt 500 ] 2>/dev/null; then
    ok "面板服务在线（上游 magpie:3430 → $UP；经 Caddy 域名入口 → $C；会话渲染归浏览器验收）"
  else bad "面板（上游=$UP 经Caddy=$C）→ 服务判定失败"; fi
fi

# ── gateway：/v1/models 列表非空 ───────────────────────────────────────────
if [ "$MODE" = "gateway" ] || [ "$MODE" = "all" ]; then
  echo "== gateway"
  C=$(code -H "Authorization: Bearer $GKEY" "$BASE/v1/models")
  if [ "$C" = "200" ] && grep -q '"data"' /tmp/vg-body.$$ && grep -q '"id"' /tmp/vg-body.$$; then
    ok "/v1/models → 200 且模型列表非空"
  else bad "/v1/models → HTTP=$C 或列表为空"; fi
fi

# ── model：最小对话有输出 ──────────────────────────────────────────────────
if [ "$MODE" = "model" ] || [ "$MODE" = "all" ]; then
  echo "== model"
  C=$(code -X POST -H "Authorization: Bearer $GKEY" -H "Content-Type: application/json" \
    -d '{"model":"our-free-model/kilo-auto/free","messages":[{"role":"user","content":"hi"}]}' \
    --max-time 90 "$BASE/v1/chat/completions")
  if [ "$C" = "200" ] && grep -q '"choices"' /tmp/vg-body.$$ && grep -q '"content"' /tmp/vg-body.$$; then
    ok "chat completions → 200 且有回复内容"
  elif [ "$C" = "429" ]; then
    # 上游免费池限额（OpenCode free limit）：部署链路正常（429=上游业务拒绝），不计 FAIL
    echo "  [LIMIT] chat completions → 429 上游免费额度用尽（部署链路通；非部署缺陷，不计失败）"
  else bad "chat completions → HTTP=$C 或回复为空"; fi
fi

# ── mcp：initialize 握手 ───────────────────────────────────────────────────
if [ "$MODE" = "mcp" ] || [ "$MODE" = "all" ]; then
  echo "== mcp"
  C=$(code -X POST -H "Authorization: Bearer $GKEY" -H "Content-Type: application/json" \
    -H "Accept: application/json, text/event-stream" \
    -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"verify-gw","version":"1.0"}}}' \
    "$BASE/mcp/magpie/hub")
  if [ "$C" = "200" ] && grep -q '"capabilities"' /tmp/vg-body.$$; then
    ok "MCP initialize → 200 且返回 capabilities"
  else bad "MCP initialize → HTTP=$C 或无 capabilities"; fi
fi

# ── help：密码门 401/200 + 页面内容 ────────────────────────────────────────
if [ "$MODE" = "help" ] || [ "$MODE" = "all" ]; then
  echo "== help（密码门）"
  C=$(code "$BASE/help/")
  if [ "$C" = "401" ]; then ok "无凭据访问 /help/ → 401（密码门生效）"; else bad "无凭据访问 /help/ → $C（期望 401）"; fi
  if [ "$HAVE_PWD" = 1 ]; then
    C=$(code "${HPASS[@]}" "$BASE/help/")
    if [ "$C" = "200" ] && grep -q '常用直达' /tmp/vg-body.$$; then ok "带凭据 /help/ → 200 且含「常用直达」"
    else bad "带凭据 /help/ → HTTP=$C 或页面缺「常用直达」"; fi
  else bad "配置缺 credentials.help_password，无法验证带凭据访问（跑 make-backup.sh 固化后重试）"; fi
fi

rm -f /tmp/vg-body.$$
if [ "$MODE" = "all" ]; then
  echo "== 汇总: PASS=$PASS FAIL=$FAIL"
  [ "$FAIL" = 0 ] || exit 1
fi
exit 0
