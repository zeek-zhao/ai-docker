#!/usr/bin/env bats
# =============================================================================
# homepage.bats —— 组件：HomePage 门户（SP-DVBOX-004 §5）
# 覆盖：:3000 200；服务卡片清单含 终端/文件/系统/VPN 且无 dsh/magpie/console 残留
# （services.yaml 为启动时 gen-homepage-yaml.sh 渲染产物）
# =============================================================================
setup() {
  HOST="${SMOKE_HOST:-127.0.0.1}"
  CFG="${HOMEPAGE_CONFIG_DIR:-/opt/homepage/config}"
}

@test "homepage: :3000 HTTP 200" {
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 "http://${HOST}:3000/")"
  [ "$code" = "200" ]
}

@test "homepage: rendered services.yaml exists and non-empty" {
  [ -s "$CFG/services.yaml" ]
}

@test "homepage: cards contain 终端/文件/系统（VPN 卡已随 v20 剥离）" {
  local S="$CFG/services.yaml"
  [ -s "$S" ] || skip "无对外链路（LAN_IP/TS 均未提供），链路卡不渲染"
  grep -q '终端' "$S"
  grep -q '文件' "$S"
  grep -q '系统' "$S"
}

@test "homepage: no dsh/magpie/console leftovers in rendered config" {
  local S="$CFG/services.yaml"
  ! grep -qiE 'dsh|magpie|console' "$S"
}

@test "homepage: no devbox legacy naming in rendered config" {
  local S="$CFG/services.yaml"
  ! grep -qiE '/magpie|magpie-container|dsh-panel' "$S"
}
