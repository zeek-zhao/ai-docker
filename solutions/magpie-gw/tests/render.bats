# =============================================================================
# render.bats —— M3 离线用例：deploy-up.sh 渲染器单测（CI 可跑，不启动容器）
# =============================================================================
setup() {
  cd "$(dirname "$BATS_TEST_FILENAME")/.."
}

@test "渲染器语法正确" {
  run bash -n deploy/deploy-up.sh
  [ "$status" -eq 0 ]
}

# 只取函数定义部分（截掉 ENVF 渲染块；中性化 STATE 硬校验行，set -e 会中断 source）
FUNC_SNIP() {
  sed '/^ENVF=/,$d; s|^\[ -f "\$STATE" \].*|:|' deploy/deploy-up.sh > /tmp/rp-funcs.sh
}

@test "state_get2 取段内键并经 strip_q 去引号" {
  local tmp; tmp=$(mktemp)
  printf 'meta:\n  host: 1.2.3.4\nmagpie:\n  gateway_key: "abc"\n' > "$tmp"
  FUNC_SNIP
  sed -i "s|^STATE=deploy-state.yaml$|STATE=$tmp|" /tmp/rp-funcs.sh
  run bash -c 'source /tmp/rp-funcs.sh; echo "[$(strip_q "$(state_get2 gateway_key magpie)")][$(state_get2 host meta)]"'
  rm -f /tmp/rp-funcs.sh "$tmp"
  [ "$output" = "[abc][1.2.3.4]" ]
}

@test "strip_q 去除单双引号" {
  FUNC_SNIP
  run bash -c "source /tmp/rp-funcs.sh; printf '%s-%s\n' \"\$(strip_q '\"xyz\"')\" \"\$(strip_q \"'y'\")\""
  rm -f /tmp/rp-funcs.sh
  [ "$output" = "xyz-y" ]
}
