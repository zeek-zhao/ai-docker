#!/usr/bin/env bats
# =============================================================================
# engine.bats —— layered-image-build 引擎单测（IMG-LAYER-002）
# 版本：v1.0 · 2026-12-10 · 维护人：zeek.zhao
# 用 fixtures/repo 最小方案（sol-x，core+ssh 两层）验证解析器/哈希敏感度/构建失败路径。
# 运行：bats solutions/layered-image-build/tests/engine.bats
# =============================================================================
E="${BATS_TEST_DIRNAME}/../scripts"
FIX="${BATS_TEST_DIRNAME}/fixtures/repo"

setup() {
  # 每个用例独立临时仓（fixture 微小，逐用例重建保证隔离；兼容不支持 setup_file 的 bats）
  TMP_REPO="$(mktemp -d /tmp/layered-enginetest.XXXXXX)"
  cp -r "${FIX}/." "${TMP_REPO}/"
  export SRC_REPO="${TMP_REPO}"
  rm -rf "${TMP_REPO}/solutions/sol-x/layered/state"
}
teardown_file() { [ -n "${TMP_REPO:-}" ] && rm -rf "${TMP_REPO}" || true; }
h() { bash "${E}/hash.sh" sol-x "$@"; }

@test "init: 清单解析 image/chain" {
  run bash -c "source '${E}/lib.sh' && layered_init sol-x && echo \"\${IMAGE}|\" && layered_chain | paste -sd, -"
  [ "$status" -eq 0 ]
  [[ "$output" == *'sol-x|'* ]]
  [[ "$output" == *'core,ssh'* ]]
}

@test "scalar: 引号与尾注释剥离（A1=\"v1\" # 注释）" {
  run bash -c "source '${E}/lib.sh' && layered_init sol-x && layered_arg_value core A1"
  [ "$status" -eq 0 ]; [ "$output" = "v1" ]
}

@test "args: 段整体摘要用于哈希（键+值行，原文含引号注释）" {
  run bash -c "source '${E}/lib.sh' && layered_init sol-x && layered_arg_keys core | paste -sd'|' -"
  [ "$status" -eq 0 ]
  [ "$output" = "A1: \"v1\"        # 引号+尾注释解析|A2: plain" ]
}

@test "copy_entries: 前缀三种 + 引号剥离" {
  run bash -c "source '${E}/lib.sh' && layered_init sol-x && layered_copy_entries ssh | paste -sd'|' -"
  [ "$status" -eq 0 ]; [ "$output" = "config/a.txt|config/b.txt|context/ctx.txt" ]
}

@test "resolve: solutions/ 与 context/ 与裸路径三种解析" {
  run bash -c "source '${E}/lib.sh' && layered_init sol-x
    layered_resolve_entry solutions/sol-x/config/a.txt | grep -q \"\${SRC_REPO}/solutions/sol-x/config/a.txt\"
    layered_resolve_entry context/ctx.txt | grep -q '\${LAYERED_DIR}/context/ctx.txt'
    layered_resolve_entry config/a.txt | grep -q \"\${SOL_DIR}/config/a.txt\""
  [ "$status" -eq 0 ]
}

@test "hash: 稳定性（同输入两次一致）" {
  H1="$(h core)"; H2="$(h core)"
  [ -n "$H1" ] && [ "$H1" = "$H2" ]
  [[ "$H1" =~ ^core-[0-9a-f]{12}$ ]]
}

@test "hash: 上游敏感（core_hash 变化 → ssh 哈希变化）" {
  H_C1="$(h core | sed 's/^core-//')"
  jq -n --arg h "$H_C1" '{"core_hash":$h}' > "${SRC_REPO}/solutions/sol-x/layered/state/layers.json" 2>/dev/null || {
    mkdir -p "${SRC_REPO}/solutions/sol-x/layered/state"
    jq -n --arg h "$H_C1" '{"core_hash":$h}' > "${SRC_REPO}/solutions/sol-x/layered/state/layers.json"
  }
  S1="$(h ssh)"
  jq --arg h "deadbeefcafe" '.core_hash=$h' "${SRC_REPO}/solutions/sol-x/layered/state/layers.json" > /tmp/lt.$$ && mv /tmp/lt.$$ "${SRC_REPO}/solutions/sol-x/layered/state/layers.json"
  S2="$(h ssh)"
  [ -n "$S1" ] && [ -n "$S2" ] && [ "$S1" != "$S2" ]
}

@test "hash: dockerfile 内容敏感" {
  H1="$(h core)"
  printf '\nRUN echo probe\n' >> "${SRC_REPO}/solutions/sol-x/dockerfiles/Dockerfile.core"
  H2="$(h core)"
  [ "$H1" != "$H2" ]
}

@test "hash: args 值敏感" {
  H1="$(h core)"
  sed -i 's/A2: plain/A2: plain2/' "${SRC_REPO}/solutions/sol-x/layered/config/layers.yaml"
  H2="$(h core)"
  [ "$H1" != "$H2" ]
}

@test "hash: copy_entries 内容敏感" {
  H1="$(h core)"
  mkdir -p "${SRC_REPO}/solutions/sol-x/layered/config"
  python3 - <<PY
import re, pathlib
p = pathlib.Path("${SRC_REPO}/solutions/sol-x/layered/config/layers.yaml")
s = p.read_text().replace("args:\n    A1:", "copy_entries:\n    - config/a.txt\n  args:\n    A1:")
p.write_text(s)
PY
  H2="$(h core)"
  [ "$H1" != "$H2" ]
}

@test "hash: copy_entries 输入缺失 → 失败并给出路径" {
  mkdir -p "${SRC_REPO}/solutions/sol-x/layered/config"
  python3 - <<PY
import pathlib
p = pathlib.Path("${SRC_REPO}/solutions/sol-x/layered/config/layers.yaml")
s = p.read_text().replace("args:\n    A1:", "copy_entries:\n    - config/missing.txt\n  args:\n    A1:")
p.write_text(s)
PY
  run h core
  [ "$status" -ne 0 ]
  [[ "$output" == *'输入不存在'* ]]
}

@test "build_one: dockerfile 缺失 → 失败" {
  mkdir -p "${SRC_REPO}/solutions/sol-x/layered/state"
  echo '{}' > "${SRC_REPO}/solutions/sol-x/layered/state/layers.json"
  rm "${SRC_REPO}/solutions/sol-x/dockerfiles/Dockerfile.core"
  run bash "${E}/build-layer.sh" sol-x core
  [ "$status" -ne 0 ]
}
