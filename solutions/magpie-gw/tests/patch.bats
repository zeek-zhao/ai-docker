# =============================================================================
# patch.bats —— patch-ofm-plugin.sh 幂等性 fixture 测试（离线可跑 · v6 优化 #12）
# 构造假 vendor 目录验证三种场景：锚点存在→打上；重复跑→幂等；锚点缺失→报错。
# 依赖：本机 docker（fixture 打进临时 alpine+node 容器；无 docker 时跳过）。
# =============================================================================
# bats 版本兼容（docs/16 §7.4）：不依赖 BATS_TEST_FILENAME；ROOT 由 run-tests.sh 注入，兜底按 $0 推导
SOLROOT="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
SOLROOT="${SOLROOT%/solutions/magpie-gw}/solutions/magpie-gw"   # 兜底 $0 指向 bats 内部时回正
[ -d "$SOLROOT" ] || SOLROOT="$PWD"
CT=""

setup() {
  [ "${SKIP_LIVE:-0}" = "1" ] && skip "SKIP_LIVE=1（离线环境）"
  command -v docker >/dev/null 2>&1 || skip "本机无 docker"
  CT="patch-fixture-$$"
  docker rm -f "$CT" >/dev/null 2>&1 || true
  docker run -d --name "$CT" -u 0 node:22-bookworm-slim sleep 600 >/dev/null
  # patch 脚本需要 node（语法校验）与 python3（补丁B 替换）
  docker exec "$CT" sh -c 'apt-get update -qq >/dev/null && apt-get install -y -qq python3 >/dev/null'
  docker exec "$CT" mkdir -p /data/plugins/node_modules/magpie-our-free-model/src
  # fixture：与 patch 脚本内锚点完全一致的 upstream 片段（合法 JS）
  docker cp "$SOLROOT/tests/fixtures/live-service.anchor.mjs" "$CT:/data/plugins/node_modules/magpie-our-free-model/src/live-service.mjs"
  docker cp "$SOLROOT/tests/fixtures/managed-runtime.anchor.mjs" "$CT:/data/plugins/node_modules/magpie-our-free-model/src/managed-runtime.mjs"
}

teardown() {
  [ -n "$CT" ] && docker rm -f "$CT" >/dev/null 2>&1 || true
}

@test "补丁首跑：两文件均打上且 node --check 通过" {
  run bash "$SOLROOT/deploy-kit/installer/patch-ofm-plugin.sh" "$CT"
  [ "$status" -eq 0 ]
  docker exec "$CT" grep -q '^    base,$' /data/plugins/node_modules/magpie-our-free-model/src/live-service.mjs
  docker exec "$CT" grep -q 'session.routable.has' /data/plugins/node_modules/magpie-our-free-model/src/managed-runtime.mjs
}

@test "补丁重复跑：幂等（第二次仍成功且不重复插入）" {
  run bash "$SOLROOT/deploy-kit/installer/patch-ofm-plugin.sh" "$CT"
  [ "$status" -eq 0 ]
  run bash "$SOLROOT/deploy-kit/installer/patch-ofm-plugin.sh" "$CT"
  [ "$status" -eq 0 ]
  N=$(docker exec "$CT" grep -c '^    base,$' /data/plugins/node_modules/magpie-our-free-model/src/live-service.mjs)
  [ "$N" = "1" ]
}

@test "锚点缺失：fail loud（退出非 0，不静默通过）" {
  docker exec "$CT" sh -c 'printf "export const changed = true;\n" > /data/plugins/node_modules/magpie-our-free-model/src/live-service.mjs'
  # live-service 锚点缺失时 patch-A 应报错退出
  run bash "$SOLROOT/deploy-kit/installer/patch-ofm-plugin.sh" "$CT"
  [ "$status" -ne 0 ]
}
