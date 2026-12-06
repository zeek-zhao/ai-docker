#!/usr/bin/env bats
# =============================================================================
# policy.bats —— v12 §6：源策略决策矩阵自动化（PROBE_CMD 假探测注入）
# 覆盖：四象限 + 延迟阈值 + GitHub 三域聚合 + 显式覆盖三种入口 + npmrc upsert 保留用户行。
# 运行：容器内 bats tests/policy.bats（root）；SP_FILE/HOME 走测试隔离路径，不碰生产状态。
# =============================================================================
# POLICY_SH：镜像内 entrypoint.d 在 /usr/local/bin/（源码仓布局为 entrypoint.d/，两者兼容）
POLICY_SH="$(ls /usr/local/bin/entrypoint.d/08-source-policy.sh /usr/local/share/devbox/entrypoint.d/08-source-policy.sh 2>/dev/null | head -1)"
[ -n "$POLICY_SH" ] || POLICY_SH="/usr/local/bin/entrypoint.d/08-source-policy.sh"
TEST_SP="/tmp/devbox-policy-test.env"
TEST_HOME="/tmp/devbox-policy-test-home"

setup() {
  rm -rf "$TEST_HOME" "$TEST_SP" "$TEST_SP.public"
  mkdir -p "$TEST_HOME"
}

teardown() {
  rm -rf "$TEST_HOME" "$TEST_SP" "$TEST_SP.public"
}

# 运行 start_source_policy（注入假探测 + 隔离路径）；$1=FAKE_GH $2=FAKE_NPM $3=FAKE_MIRROR $4=FAKE_GH_T $5=FAKE_CODELOAD $6=额外env
run_policy() {
  POLICY_TEST_SPFILE="$TEST_SP" POLICY_TEST_HOME="$TEST_HOME" \
  FAKE_GH="$1" FAKE_NPM="$2" FAKE_MIRROR="$3" FAKE_GH_T="${4:-0.1}" FAKE_CODELOAD="${5:-$1}" \
  SOURCE_POLICY="${SOURCE_POLICY_OVERRIDE:-}" NPM_REGISTRY="${NPM_REGISTRY_OVERRIDE:-}" \
  bash -c '
    log() { :; }   # stub：08 模块依赖 entrypoint.sh 的 log
    fake_probe() {
      local var t
      case "$1" in
        *api.github.com*)      var=$FAKE_GH;     t=${FAKE_GH_T:-0.1} ;;
        *codeload.github.com*) var=$FAKE_CODELOAD; t=${FAKE_GH_T:-0.1} ;;
        *github.com*)          var=$FAKE_GH;     t=${FAKE_GH_T:-0.1} ;;
        *npmjs*)               var=$FAKE_NPM;    t=${FAKE_NPM_T:-0.1} ;;
        *npmmirror*)           var=$FAKE_MIRROR; t=${FAKE_MIRROR_T:-0.1} ;;
        *) return 1 ;;
      esac
      [ "$var" = "ok" ] || return 1
      echo "$t"
    }
    export PROBE_CMD=fake_probe
    source '"$POLICY_SH"'
    start_source_policy
  ' >/dev/null 2>&1
  MODE=$(sed -n 's/^SOURCE_POLICY_MODE="\(.*\)"$/\1/p' "$TEST_SP" | head -1)
  REG=$(sed -n 's/^SOURCE_NPM_REGISTRY="\(.*\)"$/\1/p' "$TEST_SP" | head -1)
}

# ---------- P 系列 ----------

@test "P1 Given 全部端点可达 When 探测 Then official 且 GH 直连（GitHub 优先口径）" {
  run_policy ok ok ok
  [ "$MODE" = "official" ]
  [ "$REG" = "https://registry.npmjs.org" ]
  grep -q '^SOURCE_GH_DIRECT="1"$' "$TEST_SP"
}

@test "P2 Given GitHub 不可达而 npmjs/镜像可达 When 探测 Then 直接 mirror（不再 official-gh-proxy）" {
  run_policy fail ok ok
  [ "$MODE" = "mirror" ]
  [ "$REG" = "https://registry.npmmirror.com" ]
  grep -q '^SOURCE_GH_DIRECT="0"$' "$TEST_SP"
}

@test "P3 Given GitHub 三域中 codeload 单独被限 When 探测 Then 视为 GitHub 不可用 → mirror" {
  run_policy ok ok ok 0.1 fail
  [ "$MODE" = "mirror" ]
}

@test "P4 Given 全部端点不可达 When 探测 Then mirror-fallback 回落且告警" {
  run_policy fail fail fail
  [ "$MODE" = "mirror-fallback" ]
  [ "$REG" = "https://registry.npmmirror.com" ]
}

@test "P5 Given 探测慢于阈值（能连但慢 9.9s>1.5s）When 探测 Then 视为不可用 → mirror" {
  run_policy ok slow ok 9.9
  [ "$MODE" = "mirror" ]
}

@test "P6 Given SOURCE_POLICY=official 显式覆盖 When 探测 Then manual-official（优先于探测）" {
  SOURCE_POLICY_OVERRIDE=official run_policy fail ok ok
  [ "$MODE" = "manual-official" ]
  [ "$REG" = "https://registry.npmjs.org" ]
}

@test "P7 Given SOURCE_POLICY=mirror 显式覆盖 When 探测 Then manual-mirror" {
  SOURCE_POLICY_OVERRIDE=mirror run_policy ok ok ok
  [ "$MODE" = "manual-mirror" ]
  [ "$REG" = "https://registry.npmmirror.com" ]
}

@test "P8 Given NPM_REGISTRY 显式 When 探测 Then manual-env-registry 且 REG=显式值" {
  NPM_REGISTRY_OVERRIDE="https://registry.example-mirror.cn" run_policy ok ok ok
  [ "$MODE" = "manual-env-registry" ]
  [ "$REG" = "https://registry.example-mirror.cn" ]
}

@test "P9 Given 用户已自加 scope/token 行 When 重算策略 Then registry/store-dir 更新而自定义行保留（幂等 upsert）" {
  printf '//registry.example-mirror.cn/:_authToken=SECRET\n@mycorp:registry=https://private.example/\nregistry=https://registry.old.cn\n' > "$TEST_HOME/.npmrc"
  SOURCE_POLICY_OVERRIDE=mirror run_policy ok ok ok
  grep -q '^registry=https://registry.npmmirror.com$' "$TEST_HOME/.npmrc"
  grep -q '^//registry.example-mirror.cn/:_authToken=SECRET$' "$TEST_HOME/.npmrc"
  grep -q '^@mycorp:registry=https://private.example/$' "$TEST_HOME/.npmrc"
  [ "$(grep -c '^registry=' "$TEST_HOME/.npmrc")" = "1" ]
}

@test "P10 Given 策略落盘 Then 只读副本 644 存在且不含代理键（dev 可自查）" {
  run_policy ok ok ok
  [ -f "$TEST_SP.public" ]
  [ "$(stat -c '%a' "$TEST_SP.public")" = "644" ]
  ! grep -q '^SOURCE_HTTP_PROXY=' "$TEST_SP.public"
  ! grep -q '^SOURCE_HTTPS_PROXY=' "$TEST_SP.public"
  grep -q '^SOURCE_POLICY_MODE=' "$TEST_SP.public"
}

@test "P11 Given 旧 GH_PROXY 仍在 When 启动 Then 弃用告警可见（v12-3）" {
  local out
  out=$(POLICY_TEST_SPFILE="$TEST_SP" POLICY_TEST_HOME="$TEST_HOME" FAKE_GH=ok FAKE_NPM=ok FAKE_MIRROR=ok \
    GH_PROXY="https://ghfast.top/" \
    bash -c '
      log() { echo "$*"; }
      source '"$POLICY_SH"'
      _probe() { echo "0.1"; return 0; }   # stub 全端点可达（source 后覆盖）
      start_source_policy
    ' 2>&1)
  printf '%s\n' "$out" | grep -q "弃用告警"
}
