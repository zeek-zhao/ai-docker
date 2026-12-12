#!/usr/bin/env bats
# =============================================================================
# xray.bats —— 组件：Xray + render-config（SP-DVBOX-004 §5）
# 覆盖：二进制存在可执行；status.json enabled；渲染 config UUID 非占位；
#       VLESS 端口监听；sharecode 订阅串生成（VPN 关闭时按 SKIP 口径）
# 运行面路径：/run/devbox/xray/{status.json,config.json}（20-render 渲染产物）
# =============================================================================
setup() {
  RUN=/run/devbox
  STATUS="$RUN/xray/status.json"
  CFG="$RUN/xray/config.json"
}

@test "xray: binary exists and executable" {
  [ -x /usr/local/bin/xray ]
  /usr/local/bin/xray version >/dev/null 2>&1
}

@test "xray: status.json exists with enabled=true when VPN on" {
  [ -s "$STATUS" ] || skip "无 status.json（VPN 未渲染）"
  if grep -q '"enabled": *false' "$STATUS"; then skip "VPN 未启用（ENABLE_VPN=0 默认形态）"; fi
  grep -q '"enabled": *true' "$STATUS"
}

@test "xray: rendered config UUID is not a placeholder" {
  [ -s "$CFG" ] || skip "无渲染配置（VPN 未渲染）"
  ! grep -qi 'PLACEHOLDER\|CHANGE_ME\|00000000-0000' "$CFG"
  grep -qE '"id": *"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"' "$CFG"
}

@test "xray: config passes -test and VLESS port listening" {
  [ -s "$CFG" ] || skip "无渲染配置（VPN 未渲染）"
  /usr/local/bin/xray run -config "$CFG" -test >/dev/null 2>&1
  local port
  port="$(grep -oE '"port": *[0-9]+' "$CFG" | grep -oE '[0-9]+' | sort -u | head -1)"
  [ -n "$port" ]
  timeout 3 bash -c "exec 3<>/dev/tcp/127.0.0.1/$port" 2>/dev/null
}

@test "xray: sharecode subscription generated (fmt files under $RUN/xray/sub)" {
  [ -s "$STATUS" ] || skip "无 status.json（VPN 未渲染）"
  grep -q '"enabled": *true' "$STATUS" || skip "VPN 未启用"
  local SUB="$RUN/xray/sub"
  [ -d "$SUB" ] || SUB="$RUN/xray"
  local n
  n="$(find "$SUB" -maxdepth 1 -type f \( -name '*.txt' -o -name '*.yaml' -o -name '*.json' \) 2>/dev/null | wc -l)"
  [ "$n" -ge 1 ]
  grep -rqE 'vless://|vmess://' "$SUB"
}
