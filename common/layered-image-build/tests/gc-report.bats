#!/usr/bin/env bats
# =============================================================================
# gc-report.bats —— gc-tags.sh --report 报表模式单测（W0-7 / IMG-05 公共部分）
# 版本：v1.1 · 2026-12-16 · 维护人：zeek.zhao
#   v1.1（AN-09 / §3 B2）：KEEP 配置化用例 8 例——keep=5 通道行为/缺省回退告警/
#   --keep 覆盖优先级/仓内策略自动发现/删除模式 packages 驱动/包缺省回落/
#   --keep 覆盖删除模式/遗留 KEEP 环境变量兼容；夹具 gc-policy-keep5.yaml、
#   gc-policy-default5.yaml；列头改「按每通道保留规则」（通道保留数可配置）。
# 口径依据：docs/01 §11.1/§11.2（每 tag 通道独立计数滚动保留 3；rolling 别名豁免；
#   patrol 报表供人工确认后另行清理）、docs/10.3 §4/§9、docs/20 §4.1.11。
# 离线原理：GC_VERSIONS_FILE 注入与 REST /versions 同构的版本对象数组跳过 API；
#   PATH 前置 curl 桩记录 DELETE 调用——断言 --report 零删除、默认模式删除语义
#   不变（候选 4、保留最近 3、DELETE 4）。
# 运行：bats common/layered-image-build/tests/gc-report.bats
# =============================================================================
E="${BATS_TEST_DIRNAME}/../scripts"
FIX="${BATS_TEST_DIRNAME}/fixtures/gc"

setup() {
  TMP_GC="$(mktemp -d /tmp/gc-report-test.XXXXXX)"
  export GC_PKG="devbox-ssh"
  export GH_TOKEN="bats-fake-pat-not-a-real-key"   # 删除路径必须持有 PAT（API 口径）；桩 curl 拦截真实网络
  export GC_VERSIONS_FILE="${FIX}/versions-report.json"
  export GC_CURL_LOG="${TMP_GC}/curl.log"
  STUB="${TMP_GC}/curl"
  {
    echo '#!/usr/bin/env bash'
    echo 'echo "$*" >> "$GC_CURL_LOG"'
    echo 'case "$*" in *DELETE*) exit 0;; esac'
    echo 'exit 0'
  } > "${STUB}"
  chmod +x "${STUB}"
  export PATH="${TMP_GC}:${PATH}"
}
teardown() { [ -n "${TMP_GC:-}" ] && rm -rf "${TMP_GC}" || true; }

dels() { { [ -f "$GC_CURL_LOG" ] && grep -c 'DELETE' "$GC_CURL_LOG"; } || echo 0; }
no_table() { ! printf '%s\n' "$1" | grep -q '^|'; }

@test "report: 表格表头恰为 5 列（镜像:tag/所属通道/最后更新时间/到期判定/建议动作）" {
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  HDR="$(printf '%s\n' "$output" | grep -F '| 镜像:tag |' || true)"
  [ -n "$HDR" ]
  COLS="$(printf '%s\n' "$HDR" | awk -F'|' '{print NF-2}')"
  [ "$COLS" -eq 5 ]
  printf '%s\n' "$output" | grep -F '| 到期判定（按每通道保留规则） | 建议动作 |'
}

@test "report: 7 个同通道快照 → 保留 3 删除 4，另 1 rolling 别名豁免（计数行）" {
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  [[ "$output" == *'保留 3，删除 4，豁免 1'* ]]
  EXPIRED="$(printf '%s\n' "$output" | grep -cF '到期（通道内第' || true)"
  KEPT="$(printf '%s\n' "$output" | grep -cF '保留（通道内第' || true)"
  EXEMPT="$(printf '%s\n' "$output" | grep -cF '| 豁免（保护正则命中） |' || true)"
  [ "$EXPIRED" -eq 4 ]; [ "$KEPT" -eq 3 ]; [ "$EXEMPT" -eq 1 ]
  # 到期行建议动作统一为人工确认后另行清理；表体共 8 行
  printf '%s\n' "$output" | grep -F '| `devbox-ssh:stable-20261204-0100` | 快照（stable-*） | 2026-12-04T01:05:00Z | 到期（通道内第 4 新，超出保留 3） | 人工确认后另行清理 |'
  ROWS="$(printf '%s\n' "$output" | grep -c '^| `devbox-ssh:' || true)"
  [ "$ROWS" -eq 8 ]
}

@test "report: 到期行排最前（第 4 新的 stable-20261204-0100 为表体首行）" {
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  FIRST="$(printf '%s\n' "$output" | grep '^| `devbox-ssh:' | head -1)"
  [[ "$FIRST" == *'stable-20261204-0100'* ]]
}

@test "report: 只读——零 DELETE 调用" {
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  [ "$(dels)" -eq 0 ]
}

@test "default: 无 --report 不输出报表（无表格/无报表提示，不误删提示）" {
  run bash "${E}/gc-tags.sh"
  [ "$status" -eq 0 ]
  no_table "$output"
  ! printf '%s\n' "$output" | grep -q '待清理'
  ! printf '%s\n' "$output" | grep -q '建议动作'
  ! printf '%s\n' "$output" | grep -q 'gc-report'
}

@test "default: 删除语义不变——候选 4、保留最近 3、DELETE 恰 4 次" {
  run bash "${E}/gc-tags.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *'候选 4，保留最近 3'* ]]
  [[ "$output" == *'完成（候选 4，保留最近 3）'* ]]
  [ "$(dels)" -eq 4 ]
}

@test "report: 合规包零待清理——删除 0、无到期行、无误删建议" {
  export GC_VERSIONS_FILE="${FIX}/versions-clean.json"
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  [[ "$output" == *'保留 2，删除 0，豁免 2'* ]]
  ! printf '%s\n' "$output" | grep -q '到期（'
  ! printf '%s\n' "$output" | grep -qF '| 人工确认后另行清理 |'
}

@test "args: 未知参数 FATAL 退出码 2（不落默认删除路径）" {
  run bash "${E}/gc-tags.sh" --bogus
  [ "$status" -eq 2 ]
  [[ "$output" == *'未知参数'* ]]
  [ "$(dels)" -eq 0 ]
}

# ---- SV-4（E 分支决议）：dsh/magpie 版本 tag 通道（保留最新 3 + latest 保护）----

@test "report: dsh 版本快照通道——4 个版本保留 3 删除 1，rolling 别名与 latest 豁免（SV-4）" {
  export GC_PKG="devbox-dsh"
  export GC_PROTECT_REGEX="^(dsh|latest)\$"
  export GC_VERSIONS_FILE="${FIX}/versions-dsh.json"
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  [[ "$output" == *'保留 3，删除 1，豁免 2'* ]]
  printf '%s\n' "$output" | grep -F '| `devbox-dsh:dsh-20261212-0300` | 版本快照（dsh-<版本>） | 2026-12-12T03:00:00Z | 到期（通道内第 4 新，超出保留 3） | 人工确认后另行清理 |'
  printf '%s\n' "$output" | grep -F '| `devbox-dsh:dsh-20261215-0300` | 版本快照（dsh-<版本>） | 2026-12-15T03:00:00Z | 保留（通道内第 1 新，≤保留 3） | 无需动作 |'
  printf '%s\n' "$output" | grep -F '| `devbox-dsh:dsh` | 豁免（保护正则） |'
  printf '%s\n' "$output" | grep -F '| `devbox-dsh:latest` | 豁免（保护正则） |'
  ROWS="$(printf '%s\n' "$output" | grep -c '^| `devbox-dsh:' || true)"
  [ "$ROWS" -eq 6 ]
}

@test "report: magpie 版本快照通道——semver-ts 保留 3 删除 1，stable/latest 豁免（SV-4）" {
  export GC_PKG="magpie"
  export GC_PROTECT_REGEX="^(magpie|stable|latest)\$"
  export GC_VERSIONS_FILE="${FIX}/versions-magpie.json"
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  [[ "$output" == *'保留 3，删除 1，豁免 2'* ]]
  printf '%s\n' "$output" | grep -F '| `magpie:2.5.2-20261212-0305` | 版本快照（magpie-<版本>） | 2026-12-12T03:05:00Z | 到期（通道内第 4 新，超出保留 3） | 人工确认后另行清理 |'
  printf '%s\n' "$output" | grep -F '| `magpie:stable` | 豁免（保护正则） |'
  printf '%s\n' "$output" | grep -F '| `magpie:latest` | 豁免（保护正则） |'
  ROWS="$(printf '%s\n' "$output" | grep -c '^| `magpie:' || true)"
  [ "$ROWS" -eq 6 ]
}

@test "default: dsh 版本 GC 删除语义——候选 4 保留 3 DELETE 1，保护正则豁免 dsh/latest（SV-4）" {
  export GC_PKG="devbox-dsh"
  export GC_PROTECT_REGEX="^(dsh|latest)\$"
  export GC_VERSIONS_FILE="${FIX}/versions-dsh.json"
  run bash "${E}/gc-tags.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *'候选 4，保留最近 3'* ]]
  [ "$(dels)" -eq 1 ]
}

@test "default: magpie 版本 GC 删除语义——候选 4 保留 3 DELETE 1，保护正则豁免 magpie/stable/latest（SV-4）" {
  export GC_PKG="magpie"
  export GC_PROTECT_REGEX="^(magpie|stable|latest)\$"
  export GC_VERSIONS_FILE="${FIX}/versions-magpie.json"
  run bash "${E}/gc-tags.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *'候选 4，保留最近 3'* ]]
  [ "$(dels)" -eq 1 ]
}

# ---- AN-09（docs/tasks/真机切换与遗留收口方案-20261216.md §3 B2）：KEEP 配置化 ----
# 优先级口径：--keep 参数 > KEEP 环境变量（遗留兼容）> gc-policy.yaml > 缺省回退 3（告警）

@test "policy: keep=5 通道行为——snap:stable 通道保留 5 删除 2（gc-policy 配置驱动）" {
  export GC_POLICY_PATH="${FIX}/gc-policy-keep5.yaml"
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  [[ "$output" == *'保留 5，删除 2，豁免 1'* ]]
  printf '%s\n' "$output" | grep -F '| `devbox-ssh:stable-20261204-0100` | 快照（stable-*） | 2026-12-04T01:05:00Z | 保留（通道内第 4 新，≤保留 5） | 无需动作 |'
  printf '%s\n' "$output" | grep -F '| `devbox-ssh:stable-20261202-0100` | 快照（stable-*） | 2026-12-02T01:05:00Z | 到期（通道内第 6 新，超出保留 5） | 人工确认后另行清理 |'
}

@test "policy: 缺省回退——策略文件不可读时告警并回退 KEEP=3（行为同硬编码期）" {
  export GC_POLICY_PATH="${TMP_GC}/no-such-gc-policy.yaml"
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  [[ "$output" == *'回退缺省 KEEP=3'* ]]
  [[ "$output" == *'保留 3，删除 4，豁免 1'* ]]
}

@test "policy: --keep 覆盖优先级高于 gc-policy 配置（--keep 2 压过通道 keep 5）" {
  export GC_POLICY_PATH="${FIX}/gc-policy-keep5.yaml"
  run bash "${E}/gc-tags.sh" --report --keep 2
  [ "$status" -eq 0 ]
  [[ "$output" == *'保留 2，删除 5，豁免 1'* ]]
}

@test "policy: 仓内策略自动发现——不设 GC_POLICY_PATH 时按脚本位置回溯仓库 config/gc-policy.yaml（缺省 3，无告警）" {
  run bash "${E}/gc-tags.sh" --report
  [ "$status" -eq 0 ]
  [[ "$output" == *'保留 3，删除 4，豁免 1'* ]]
  ! printf '%s\n' "$output" | grep -q '回退缺省'
}

@test "policy: 删除模式配置驱动——packages.devbox-ssh=5 → 候选 2、DELETE 恰 2" {
  export GC_POLICY_PATH="${FIX}/gc-policy-default5.yaml"
  run bash "${E}/gc-tags.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *'候选 2，保留最近 5'* ]]
  [ "$(dels)" -eq 2 ]
}

@test "policy: 删除模式缺省回落——包未列入 packages 时取 default_keep=5（GC_PKG=magpie）" {
  export GC_PKG="magpie"
  export GC_POLICY_PATH="${FIX}/gc-policy-default5.yaml"
  run bash "${E}/gc-tags.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *'候选 2，保留最近 5'* ]]
  [ "$(dels)" -eq 2 ]
}

@test "policy: --keep 覆盖删除模式（--keep 9 压过 default_keep=5 → 零删除）" {
  export GC_POLICY_PATH="${FIX}/gc-policy-default5.yaml"
  run bash "${E}/gc-tags.sh" --keep 9
  [ "$status" -eq 0 ]
  [[ "$output" == *'无需回收'* ]]
  [ "$(dels)" -eq 0 ]
}

@test "policy: 遗留 KEEP 环境变量兼容——压过 gc-policy 配置（KEEP=4 → 候选 3）" {
  export GC_POLICY_PATH="${FIX}/gc-policy-default5.yaml"
  export KEEP=4
  run bash "${E}/gc-tags.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *'候选 3，保留最近 4'* ]]
  [ "$(dels)" -eq 3 ]
}
