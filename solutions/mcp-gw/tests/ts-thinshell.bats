#!/usr/bin/env bats
# =============================================================================
# ts-thinshell.bats —— TS-03 断言：mcp-gw 内零 Tailscale 业务逻辑副本（薄壳归 common/ts）
#   背景：mcp-gw 无 tailscale 目录、无 ts 调用点（2026-12-15 勘查，
#   登记：docs/tasks/执行记录-W1-GW.md · solutions/mcp-gw/docs/03-验证记录.md V10）。
#   口径：tailscale.* 配置键（config-lib.sh 渲染 local-config.yaml）是配置 schema，非业务逻辑；
#        业务逻辑指纹取自 common/ts 的设备 API 形态（create-node / find-device / remove-node /
#        ts-cli / api.tailscale.com / /api/v2/device / controlplane.tailscale / login-server /
#        tailscale up|set / tools/tailscale）；扫描代码/配置/脚本区（--exclude-dir=docs——
#        docs/03 的 TS-03 登记节按口径列举指纹文本，登记非副本，豁免）。
# =============================================================================
setup() {
  # 兼容 bats 1.2–1.11：优先入口注入（run-tests.sh），否则按测试文件路径推导，再退 cwd
  ROOT="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
  ROOT="${ROOT%/solutions/mcp-gw}/solutions/mcp-gw"   # 兜底 $0 指向 bats 内部时回正
  [ -d "$ROOT" ] || ROOT="$PWD"
}

@test "TS-03: mcp-gw 内无 TS 业务逻辑副本（设备 API 指纹零命中）" {
  local pats='create-node|find-device|remove-node|ts-cli|api\.tailscale\.com|/api/v2/device|controlplane\.tailscale|login-server|tailscale up|tailscale set|tools/tailscale'
  run grep -rniE --exclude=ts-thinshell.bats --exclude-dir=docs "$pats" "$ROOT"
  [ "$status" -eq 1 ]        # 1=无命中；0 或 2 均判失败
  [ -z "$output" ]
}

@test "TS-03: 「无调用点」结论已登记（docs 可追溯）" {
  grep -q 'TS-03' "$ROOT/docs/03-验证记录.md"
  grep -q '无调用点' "$ROOT/docs/03-验证记录.md"
}
