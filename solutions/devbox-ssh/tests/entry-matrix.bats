#!/usr/bin/env bats
# =============================================================================
# entry-matrix.bats —— 「服务 × 入口」1v1 矩阵用例（v10 T4/T5/T6 · v4 口径）
# 运行：容器内 bats /tests/entry-matrix.bats（或 run-tests.sh 拷入执行）
# 入口：M1 容器 localhost（必测）｜ M2 LAN IP（需 WB_LAN_IP）｜ M3 TS 100.x（需 WB_TS_IP，
#       v4 起 Tailscale 由 devbox-ts 独立容器承载，主容器无 ts-hosts 文件）｜
#       M4 分享码（门户侧，容器内 SKIP——由门户 browser-e2e + CI 覆盖）
# 服务矩阵（v4）：Caddy(8000)/HomePage(3000)/ttyd /term(7681)/FileShare(8081)/SysView(8082)/sshd(22)；
#       DSH/Magpie/MCP 网关已剥离（独立容器，入口矩阵归 devbox-ts/仓主仓回归）。
# 无环境时显式 SKIP 并写明缺失 env（T6：不允许静默漏测）。
# =============================================================================
setup() {
  HOST="${SMOKE_HOST:-127.0.0.1}"
  PORT="${WEB_PORT:-8000}"
  BASE="${DEVBOX_BURL:-https://${HOST}:${PORT}}"   # v20-AC：全站 https（自签，curl 带 -k）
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
  [ -n "${WB_LAN_IP:-}" ] && LAN_BASE="https://${WB_LAN_IP}:${PORT}" || true   # v20-AC：https+防 setup && 短路失败
  TS_BASE=""
  [ -n "${WB_TS_IP:-}" ] && TS_BASE="https://${WB_TS_IP}:${PORT}" || true      # v20-AC：https+防 setup && 短路失败
}
teardown() { rm -f "$JAR"; }

# —— 入口可用性守卫（T6：SKIP 必须写明缺失 env）——
need_lan() { [ -n "$LAN_BASE" ] || skip "缺 WB_LAN_IP（LAN 入口未提供，跳过；真机清单见 tests/REAL-HOST.md M2 列）"; }
need_ts()  { [ -n "$TS_BASE" ] || skip "缺 WB_TS_IP（TS 入口未提供，跳过；v4 起 TS 面由 devbox-ts 承载，真机清单见 tests/REAL-HOST.md M3 列）"; }

# —— 服务断言（$1=BASE）——
chk_auth() {
  local c; c=$(curl -sk --max-time 20 -o /dev/null -w '%{http_code}' "$1/login")
  case "$c" in 200|302) ;; *) { printf "%s\n" "认证门 /login → $c" >&2; return 1; };; esac
}
chk_home() {
  local c; c=$(curl -sk --max-time 20 -b "$JAR" -o /dev/null -w '%{http_code}' "$1/")
  case "$c" in 200|302) ;; *) { printf "%s\n" "导航首页 / → $c" >&2; return 1; };; esac
}
chk_term() {
  local c; c=$(curl -skL --max-time 20 -b "$JAR" -o /dev/null -w "%{http_code}" "$1/term")   # v20-AC：https 需 -k；/term 经 Caddy 308 → -L 跟随
  case "$c" in 200) ;; *) { printf "%s\n" "Web 终端 /term → $c（裸访问应 401 已由 B4 覆盖）" >&2; return 1; };; esac
}
chk_sysview() {
  local c; c=$(curl -sk --max-time 20 -o /dev/null -w '%{http_code}' http://127.0.0.1:8082/)
  case "$c" in 200|302) ;; *) { printf "%s\n" "SysView :8082 → $c" >&2; return 1; };; esac
}

# ============ M1 容器 localhost（CI 必测） ============
@test "M1-auth    Given 认证门 When localhost Then 可达"   { chk_auth "$BASE"; }
@test "M1-home    Given 导航首页 When localhost Then 可达" { chk_home "$BASE"; }
@test "M1-term    Given Web 终端 When localhost+会话 Then 200" { chk_term "$BASE"; }
@test "M1-fshare  Given 文件共享 When localhost:8081 Then 200" {
  local c; c=$(curl -sk --max-time 20 -o /dev/null -w '%{http_code}' http://127.0.0.1:8081/file-share/)
  [ "$c" = "200" ] || { printf "%s\n" "文件共享 :8081/file-share → $c" >&2; return 1; }
}
@test "M1-sysview Given 系统视图 When localhost:8082 Then 200" { chk_sysview; }
@test "M1-sshd    Given sshd When localhost:22 Then 横幅可握手" {
  local banner; banner=$(timeout 5 bash -c 'exec 3<>/dev/tcp/127.0.0.1/22 && head -c 32 <&3' || true)
  [[ "$banner" == SSH-* ]] || { printf "%s\n" "sshd :22 无 SSH 横幅" >&2; return 1; }
}
@test "M1-vpnsub  Given VPN 订阅 When 容器内 Then 显式 SKIP（门户侧专属）" {
  skip "VPN 订阅页/配置属 portal：本地三格式由 vpn-sub.sh 生成（VP3 覆盖），订阅入口由门户侧覆盖（矩阵 N/A）"
}

# ============ M2 LAN IP（需 WB_LAN_IP） ============
@test "M2-auth    Given 认证门 When LAN IP Then 可达"   { need_lan; chk_auth "$LAN_BASE"; }
@test "M2-home    Given 导航首页 When LAN IP Then 可达" { need_lan; chk_home "$LAN_BASE"; }
@test "M2-term    Given Web 终端 When LAN IP+会话 Then 200" { need_lan; chk_term "$LAN_BASE"; }
@test "M2-fshare  Given 文件共享 When LAN IP Then 直连端口不暴露（设计）" {
  LAN_T=$(lan_ip_probe) || skip "无 LAN IP 可探测（沙箱环境显式 SKIP）"
  need_lan
  skip ":8081/:8082/:3000/:22 不在宿主端口映射（compose 仅 8000/2222），经 Caddy 代理访问——直连 LAN 断言 N/A"
}

# ============ M3 TS 100.x（需 WB_TS_IP；v4 TS 面归 devbox-ts） ============
@test "M3-auth    Given 认证门 When TS 100.x Then 可达"   { need_ts; chk_auth "$TS_BASE"; }
@test "M3-home    Given 导航首页 When TS 100.x Then 可达" { need_ts; chk_home "$TS_BASE"; }
@test "M3-term    Given Web 终端 When TS 100.x+会话 Then 200" { need_ts; chk_term "$TS_BASE"; }

# ============ M4 分享码（门户侧，容器内显式 SKIP） ============
@test "M4-portal  Given 分享码入口 When 容器内 Then 显式 SKIP（门户侧覆盖）" {
  skip "L1 sharecode→L2 portal→L3 auth-gate 链路属门户：由门户侧 browser-e2e 与 CI portal-acceptance 覆盖，且需 WB_SHARECODE/门户域名 env"
}
