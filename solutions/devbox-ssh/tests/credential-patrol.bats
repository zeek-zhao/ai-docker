#!/usr/bin/env bats
# KEY-02: 凭证轮换巡检提醒——清单生成函数离线跑通（假日期数据）断言输出格式
# 工具: tools/ops/credential-patrol.sh（只读，不自动轮换）

T="$BATS_TEST_DIRNAME/.."
P="$T/tools/ops/credential-patrol.sh"
F="$T/tests/fixtures/credential-patrol-fixture.yaml"

@test "KEY-02: 清单函数离线跑通——五态输出格式断言（假日期数据 --date 2026-12-15）" {
  [ -x "$P" ] || chmod +x "$P"
  run bash "$P" --file "$F" --date 2026-12-15
  echo "$output" >&3
  [ "$status" -eq 0 ]
  [[ "$output" == *"OVERDUE|cred-a|周期90d|上次轮换2026-07-01|应轮换2026-09-29|已超期77d"* ]]
  [[ "$output" == *"OVERDUE|cred-g|周期90d|上次轮换2026-09-01|应轮换2026-11-30|已超期15d"* ]]
  [[ "$output" == *"DUE_SOON|cred-b|周期90d|上次轮换2026-10-01|应轮换2026-12-30|剩15d"* ]]
  [[ "$output" == *"OK|cred-c|周期180d|上次轮换2026-12-01|应轮换2027-05-30|剩166d"* ]]
  [[ "$output" == *"OK|gh_token|周期180d|上次轮换2026-08-01|应轮换2027-01-28|剩44d"* ]]
  [[ "$output" == *"UNKNOWN|cred-d|缺登记"* ]]
  [[ "$output" == *"NOFIXED|cred-e|三档制③会话类/revoke-制: 随登出轮换, 不设固定周期"* ]]
  [[ "$output" == *"汇总: OVERDUE=2 DUE_SOON=1 OK=2 UNKNOWN=1 NOFIXED=1"* ]]
}

@test "KEY-02: 巡检输出零凭证值+零网络依赖（只读 meta 键）" {
  out="$(bash "$P" --file "$F" --date 2026-12-15)"
  ! grep -Eq 'ghp_|token[[:space:]]*[:=]|password[[:space:]]*[:=]' <<<"$out" || {
    # 输出中允许出现字段名仅为状态行格式不含值——上面 grep 命中即失败
    false
  }
  ! grep -qE 'curl|gh api|api.github.com|wget' "$P"
  # 重复执行幂等（同一 --date 输出一致）
  out2="$(bash "$P" --file "$F" --date 2026-12-15)"
  [ "$out" = "$out2" ]
}
