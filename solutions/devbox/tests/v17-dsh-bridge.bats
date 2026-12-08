#!/usr/bin/env bats
# =============================================================================
# v17.bats —— v17 RF：权限守卫（RF-007 P0-1′）与 library 桥接（RF-007 指令/技能）
# 运行：tests/run-tests.sh <容器> v17.bats（容器内执行）。
# 口径：容器内文件属主/权限 + 托管块 marker；浏览器链路 B9–B11 由
# tools/runtime/e2e-browser.mjs 覆盖，本文件不重复。
# =============================================================================

DSH_HOME="/home/${DEV_USER:-dev}/.dsh"

# ---------- 权限守卫系列 ----------

@test "RF-PERM1 Given 三 profile patch When 查属主与权限 Then 全 dev 且 664" {
  for prof in web desktop headless; do
    f="$DSH_HOME/profiles/$prof/cordis.patch.yml"
    [ -f "$f" ] || skip "$f 不存在（dsh web 未初始化，SKIP 不谎报）"
    [ "$(stat -c %U "$f")" = "dev" ]
    [ "$(stat -c %a "$f")" = "664" ]
  done
}

@test "RF-PERM2 Given 全局凭据文件 When 查属主与权限 Then 全 dev 且 600" {
  for f in "$DSH_HOME/settings.yaml" "$DSH_HOME/.credentials.yaml"; do
    [ -f "$f" ] || skip "$f 不存在"
    [ "$(stat -c %U "$f")" = "dev" ]
    [ "$(stat -c %a "$f")" = "600" ]
  done
}

@test "RF-PERM3 Given magpie 重写 patch（模拟错位）When 守卫周期后复查 Then 收敛回 dev664" {
  f="$DSH_HOME/profiles/web/cordis.patch.yml"
  [ -f "$f" ] || skip "patch 不存在"
  docker_test_skip_guard
  # 模拟 magpie 侧 root 写入（root:600）
  chown 0:0 "$f" && chmod 600 "$f"
  [ "$(stat -c %U:%a "$f")" = "root:600" ]
  # 守卫周期 15s + 余量
  sleep 20
  [ "$(stat -c %U:%a "$f")" = "dev:664" ]
}

# ---------- library 桥接系列 ----------

@test "RF-BRIDGE1 Given glue 循环 When 查工作区 AGENTS.md Then 含托管块与 marker" {
  f="/home/${DEV_USER:-dev}/data/AGENTS.md"
  [ -f "$f" ] || skip "AGENTS.md 不存在（magpie glue 未运行）"
  grep -q "BEGIN magpie-library-instructions" "$f"
  grep -q "END magpie-library-instructions" "$f"
  grep -q "DEVBOX-MCP-V17" "$f"
}

@test "RF-BRIDGE2 Given glue 循环 When 查工作区 PROJECT.md Then 含托管块" {
  f="/home/${DEV_USER:-dev}/data/PROJECT.md"
  [ -f "$f" ] || skip "PROJECT.md 不存在"
  grep -q "BEGIN magpie-library-instructions" "$f"
}

@test "RF-BRIDGE3 Given library 技能 When 查 ~/.dsh/skills Then 两技能齐备且属主 dev" {
  d="$DSH_HOME/skills"
  [ -d "$d" ] || skip "skills 目录不存在"
  for s in devbox-env-report devbox-mcp-smoke; do
    [ -f "$d/$s/SKILL.md" ]
    [ "$(stat -c %U "$d/$s")" = "dev" ]
  done
}

docker_test_skip_guard() {
  # 守卫循环由 60-dsh.sh entrypoint 启动；检测标志文件防误跑
  grep -q "_perm_repair" /usr/local/bin/entrypoint.d/60-dsh.sh 2>/dev/null \
    || skip "60-dsh.sh 无守卫实现（旧镜像）"
}
