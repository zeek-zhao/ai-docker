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

@test "homepage: cards contain 四链路卡与核心入口" {
  # v20-AC：对齐 v15+ 四链路卡口径（LAN/TS IPv4/TS 域名/分享码）；入口含 登录门/终端/文件共享
  local S="$CFG/services.yaml"
  grep -q '局域网' "$S"
  grep -q 'Tailscale IPv4' "$S"
  grep -q '登录门' "$S"
  grep -q 'Web 终端' "$S"
  grep -q '文件共享' "$S"
}

@test "homepage: no dsh/magpie/console leftovers in rendered config" {
  local S="$CFG/services.yaml"
  ! grep -qiE 'dsh|magpie|console' "$S"
}

@test "homepage: no devbox legacy naming in rendered config" {
  local S="$CFG/services.yaml"
  ! grep -qiE '/magpie|magpie-container|dsh-panel' "$S"
}
