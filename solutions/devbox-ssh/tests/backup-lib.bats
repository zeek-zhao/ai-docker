#!/usr/bin/env bats
# =============================================================================
# backup-lib.bats —— devbox-ssh 备份库薄壳断言（BK-05 单仓迁移收敛）
# 宿主侧离线跑：bats tests/backup-lib.bats；镜像内（无 common 正源）自动 skip 不阻塞 run-tests
# =============================================================================
LIB_LOCAL="$BATS_TEST_DIRNAME/../../../common/backup-lib.sh"
LIB_KIT=/kit/common/backup-lib.sh

@test "BK-05: lib/backup-lib.sh 薄壳转发 common 正源（bk_* 契约 + BK_KEEP 默认 5）" {
  if [ ! -f "$LIB_LOCAL" ] && [ ! -f "$LIB_KIT" ]; then
    skip "无 common 正源（镜像内构建上下文未含 common，接线遗留见执行记录）"
  fi
  run bash -c "source '$BATS_TEST_DIRNAME/../lib/backup-lib.sh'; type bk_push_file >/dev/null && type bk_token >/dev/null && type bk_snapshot_push >/dev/null && echo OK-\$(bk_keep)"
  [ "$status" -eq 0 ]
  [[ "$output" == "OK-5" ]]
}

@test "BK-05: 方案侧无第二套备份实现（lib/ 仅薄壳，无 config-lib 分叉）" {
  [ ! -e "$BATS_TEST_DIRNAME/../lib/config-lib.sh" ]
  ! grep -rq 'api.github.com' "$BATS_TEST_DIRNAME/../lib/" "$BATS_TEST_DIRNAME/../tools/v21/config-push" "$BATS_TEST_DIRNAME/../tools/v21/config-fetch"
}

@test "BK-03: 方案侧运行时无 BK_KEEP 覆写（统一走默认 5；保留口径见 docs/00-v21方案书 D3-修订）" {
  ! grep -rq 'BK_KEEP' "$BATS_TEST_DIRNAME/../tools/"
}
