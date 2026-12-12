#!/usr/bin/env bats
# =============================================================================
# entry-matrix.bats —— 「服务 × 入口」1v1 矩阵用例（v10 T4/T5/T6）
# 运行：容器内 bats /tests/entry-matrix.bats（或 run-tests.sh 挂载执行）
# 入口：M1 容器 localhost（必测）｜ M2 LAN IP（需 WB_LAN_IP）｜ M3 TS 100.x（需 WB_TS_IP 或 ts-hosts）｜
#       M4 分享码（门户侧，容器内 SKIP——由 develop/devbox/workbuddy/tests/browser-e2e.py + CI portal-acceptance 覆盖）
# 无环境时显式 SKIP 并写明缺失 env（T6：不允许静默漏测）。
# =============================================================================
setup() {
  HOST="${SMOKE_HOST:-127.0.0.1}"
  PORT="${WEB_PORT:-8000}"
  BASE="${DEVBOX_BURL:-https://${HOST}:${PORT}}"
  RUN=/run/devbox
  SUMMARY="${RUN}/SERVICES.md"
  DEV_PW=$(sed -n 's|^.*dev / \([^ （（]*\).*$|\1|p' "$SUMMARY" | head -1)
  JAR=$(mktemp)
  # 登录种 cookie（认证门 + 受保护服务共用）
  _tries=0
  until [ "$(curl -sk --max-time 20 -c "$JAR" -o /dev/null -w '%{http_code}' \
      --data-urlencode "username=dev" --data-urlencode "password=$DEV_PW" "$BASE/login")" = "302" ]; do
    _tries=$((_tries + 1)); [ "$_tries" -ge 3 ] && break; sleep 2
  done
  # 入口地址：M2 LAN / M3 TS（缺 env 则置空，用例内 skip）
  LAN_BASE=""
  [ -n "${WB_LAN_IP:-}" ] && LAN_BASE="https://${WB_LAN_IP}:${PORT}"
  TS_BASE=""
  if [ -n "${WB_TS_IP:-}" ]; then TS_BASE="https://${WB_TS_IP}:${PORT}"
  elif [ -s /run/devbox/dsh/ts-hosts ]; then
    _tsip="$(grep -oE '^100\.[0-9]+\.[0-9]+\.[0-9]+$' /run/devbox/dsh/ts-hosts | head -1)"
    [ -n "$_tsip" ] && TS_BASE="https://${_tsip}:${PORT}"
  fi
}
teardown() { rm -f "$JAR"; }

# —— 入口可用性守卫（T6：SKIP 必须写明缺失 env）——
need_lan() { [ -n "$LAN_BASE" ] || skip "缺 WB_LAN_IP（LAN 入口未提供，跳过；真机清单见 tests/REAL-HOST.md M2 列）"; }
need_ts()  { [ -n "$TS_BASE" ] || skip "缺 WB_TS_IP/ts-hosts（TS 100.x 入口未提供，跳过；真机清单见 tests/REAL-HOST.md M3 列）"; }

# —— 服务断言（$1=BASE，$2=服务标签）——
chk_auth() {
  local c; c=$(curl -sk --max-time 20 -o /dev/null -w '%{http_code}' "$1/login")
  case "$c" in 200|302) ;; *) { printf "%s\n" "认证门 /login → $c" >&2; return 1; };; esac
}
chk_home() {
  local c; c=$(curl -sk --max-time 20 -b "$JAR" -o /dev/null -w '%{http_code}' "$1/")
  case "$c" in 200|302) ;; *) { printf "%s\n" "导航首页 / → $c" >&2; return 1; };; esac
}
chk_term() {
  local c; c=$(curl -skL --max-time 20 -b "$JAR" -o /dev/null -w '%{http_code}' "$1/term")   # v14: /term 经 Caddy 308 → /term/ 跟随
  case "$c" in 200) ;; *) { printf "%s\n" "Web 终端 /term → $c（裸访问应 401 已由 B4 覆盖）" >&2; return 1; };; esac
}
chk_dsh() {
  local c1 c2
  c1=$(curl -sk --max-time 20 -b "$JAR" -o /dev/null -w '%{http_code}' "$1/dsh/")
  c2=$(curl -sk --max-time 20 -o /dev/null -w '%{http_code}' "$1/dsh/")
  case "$c1" in 200|401|302) ;; *) { printf "%s\n" "DSH /dsh/（带会话）→ $c1" >&2; return 1; };; esac   # v14: DSH 需自身 token（B4.3 链路覆盖），会话 cookie 不直通 → 401 合法
  case "$c2" in 401|302|308) ;; *) { printf "%s\n" "DSH 未认证应 401/302 → $c2" >&2; return 1; };; esac
}
chk_magpie() {
  # v20 D2：gw 模式下先探 gw 可达性，不可达 skip（CI 沙箱无 gw 栈，不谎报失败）
  local gw="${MAGPIE_GW_URL:-http://127.0.0.1:3425}" pc
  case "$gw" in ""|http://127.0.0.1:3425|http://localhost:3425) : ;; *)
    pc=$(curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "${MAGPIE_PANEL_BASE:-https://127.0.0.1:8000}/magpie/" 2>/dev/null || true)
    [ "$pc" != "000" ] || skip "magpie-gw 不可达（${MAGPIE_PANEL_BASE:-https://127.0.0.1:8000}）；SKIP 不谎报" ;;
  esac
  local c; c=$(curl -skL --max-time 20 -b "$JAR" -o /dev/null -w '%{http_code}' "$1/magpie/")
  # v14: magpie 面板自带 k 门禁——仅会话 cookie 时 302/401 合法；k 兑换→200 由 smoke B3.3 覆盖
  case "$c" in 200|302|401) ;; *) { printf "%s\n" "Magpie /magpie/（带会话）→ $c" >&2; return 1; };; esac
}

# ============ M1 容器 localhost（CI 必测） ============
@test "M1-auth    Given 认证门 When localhost Then 可达"   { chk_auth "$BASE"; }
@test "M1-home    Given 导航首页 When localhost Then 可达" { chk_home "$BASE"; }
@test "M1-term    Given Web 终端 When localhost+会话 Then 200" { chk_term "$BASE"; }
@test "M1-fshare  Given 文件共享 When localhost:8081 Then 200" {
  local c; c=$(curl -sk --max-time 20 -o /dev/null -w '%{http_code}' http://127.0.0.1:8081/file-share/)
  [ "$c" = "200" ] || { printf "%s\n" "文件共享 :8081/file-share → $c" >&2; return 1; }
}
@test "M1-sysview Given 系统视图 When localhost:9090 Then 200" {
  # v14 已裁剪 :9090 系统视图服务（入口矩阵收敛到 8000/8080 单一 Caddy 面）
  skip "v14 已移除 :9090 系统视图（属 v13 遗留入口）"
}
@test "M1-dsh     Given DSH When localhost+会话 Then 200/401 链" { chk_dsh "$BASE"; }
@test "M1-magpie  Given Magpie When localhost+会话 Then 200" { chk_magpie "$BASE"; }
@test "M1-mcp     Given MCP 网关 When localhost:3425/v1 Then models 应答" {
  curl -skf --max-time 10 "${MAGPIE_GW_URL:-http://127.0.0.1:3425}/healthz" >/dev/null 2>&1 || skip "magpie 网关不可达（未启用或 gw 栈缺席）"
  local body; body=$(curl -sk --max-time 10 http://127.0.0.1:3425/v1/models)
  echo "$body" | grep -q '"data"' || { printf "%s\n" "MCP /v1/models 无 data 字段" >&2; return 1; }
}
@test "M1-monitor Given 监控页 When 容器内 Then 显式 SKIP（门户侧专属）" {
  skip "/monitor 属 workbuddy 门户（portal server.js）：容器内不存在，由门户侧 browser-e2e.py + CI portal-acceptance 覆盖（T5 矩阵 N/A）"
}
@test "M1-vpnsub  Given VPN 订阅 When 容器内 Then 显式 SKIP（门户侧专属）" {
  skip "VPN 订阅页/配置属 portal：本地三格式由 vpn-sub.sh 生成（VP3 覆盖），订阅入口由门户侧覆盖（T5 矩阵 N/A）"
}

# ============ M2 LAN IP（需 WB_LAN_IP） ============
@test "M2-auth    Given 认证门 When LAN IP Then 可达"   { need_lan; chk_auth "$LAN_BASE"; }
@test "M2-home    Given 导航首页 When LAN IP Then 可达" { need_lan; chk_home "$LAN_BASE"; }
@test "M2-term    Given Web 终端 When LAN IP+会话 Then 200" { need_lan; chk_term "$LAN_BASE"; }
@test "M2-dsh     Given DSH When LAN IP+会话 Then 200/401 链" { need_lan; chk_dsh "$LAN_BASE"; }
@test "M2-magpie  Given Magpie When LAN IP+会话 Then 200" { need_lan; chk_magpie "$LAN_BASE"; }
@test "M2-fshare  Given 文件共享 When LAN IP Then 直连端口不暴露（设计）" {
  need_lan
  skip ":8081/:9090/:3425 不在宿主端口映射（compose 仅 8080/2222），经 caddy/门户代理访问——直连 LAN 断言 N/A"
}
@test "M2-mcp     Given MCP 网关 When LAN IP Then 同上（设计 N/A）" { need_lan; skip "直连端口不暴露，见 M2-fshare 说明"; }

# ============ M3 TS 100.x（需 WB_TS_IP / ts-hosts） ============
@test "M3-auth    Given 认证门 When TS 100.x Then 可达"   { need_ts; chk_auth "$TS_BASE"; }
@test "M3-home    Given 导航首页 When TS 100.x Then 可达" { need_ts; chk_home "$TS_BASE"; }
@test "M3-term    Given Web 终端 When TS 100.x+会话 Then 200" { need_ts; chk_term "$TS_BASE"; }
@test "M3-dsh     Given DSH When TS 100.x+会话 Then 200/401 链" { need_ts; chk_dsh "$TS_BASE"; }
@test "M3-magpie  Given Magpie When TS 100.x+会话 Then 200" { need_ts; chk_magpie "$TS_BASE"; }

# ============ M4 分享码（门户侧，容器内显式 SKIP） ============
@test "M4-portal  Given 分享码入口 When 容器内 Then 显式 SKIP（门户侧覆盖）" {
  skip "L1 sharecode→L2 portal→L3 auth-gate 链路属门户：由 develop/devbox/workbuddy/tests/browser-e2e.py（本地）与 CI portal-acceptance（手动触发）覆盖，且需 WB_SHARECODE/门户域名 env"
}
