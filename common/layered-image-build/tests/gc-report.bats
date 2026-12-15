#!/usr/bin/env bats
# =============================================================================
# gc-report.bats —— gc-tags.sh --report 报表模式单测（W0-7 / IMG-05 公共部分）
# 版本：v1.0 · 2026-12-15 · 维护人：zeek.zhao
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
  printf '%s\n' "$output" | grep -F '| 到期判定（按每通道保留 3 规则） | 建议动作 |'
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
