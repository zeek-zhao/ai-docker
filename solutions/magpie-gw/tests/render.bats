# =============================================================================
# render.bats —— M3 离线用例：deploy-up.sh 渲染器单测（CI 可跑，不启动容器）
# =============================================================================
setup() {
  # bats 版本兼容（docs/16 §7.4）：不依赖 BATS_TEST_FILENAME；ROOT 由 run-tests.sh 注入，兜底按 $0 推导
  ROOT="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
  ROOT="${ROOT%/solutions/magpie-gw}/solutions/magpie-gw"   # 兜底 $0 指向 bats 内部时回正
  [ -d "$ROOT" ] || ROOT="$PWD"
  cd "$ROOT"
}

@test "渲染器语法正确" {
  run bash -n deploy/deploy-up.sh
  [ "$status" -eq 0 ]
}

# 只取适配层函数定义（sget/sg2/strip_q——v20-P2 一份化后等价旧 state_get2+strip_q）
ADAPT_SNIP() {
  sed -n '/^sget(){/,/^}/p; /^sg2(){/,/^}/p; /^strip_q() {/p' deploy/deploy-up.sh > /tmp/rp-adapt.sh
}

@test "sget/sg2 取段内键并经 strip_q 去引号（cfg_get 链）" {
  local work; work=$(mktemp -d)
  printf 'meta:\n  host: 1.2.3.4\nmagpie:\n  gateway_key: "abc"\n' > "$work/config.yaml"
  ADAPT_SNIP
  # config-lib.sh 在仓根 common/，而 ROOT 口径=方案根（run-tests.sh 注入），故以仓根作 bash -c 的 $0
  local repo; repo="$(cd "$ROOT/../.." && pwd)"
  run bash -c 'source "$0/common/config-lib.sh"; source /tmp/rp-adapt.sh; export MAGPIE_GW_WORK="$1"; printf "[%s][%s][%s]" "$(sget magpie gateway_key)" "$(sget meta host)" "$(sg2 gateway_key magpie deploy)"' "$repo" "$work"
  rm -rf "$work" /tmp/rp-adapt.sh
  [ "$output" = "[abc][1.2.3.4][abc]" ]
}

@test "strip_q 去除单双引号" {
  ADAPT_SNIP
  run bash -c "source /tmp/rp-adapt.sh; printf '%s-%s\n' \"\$(strip_q '\"xyz\"')\" \"\$(strip_q \"'y'\")\""
  rm -f /tmp/rp-adapt.sh
  [ "$output" = "xyz-y" ]
}
