#!/usr/bin/env bats
# =============================================================================
# layered-schema.bats —— mcp-gw 分层构建清单离线校验（IMG-02 双接入，2026-12-15）
# 引擎 common/layered-image-build 无独立 schema 校验命令：本文件以引擎 lib.sh/hash.sh
# 实现三组离线断言（无 docker/无网络）：
#   t1 结构：清单头、层齐全、Dockerfile 实存、内部链 from_layer/from_arg 成对、
#           args 键大写且 Dockerfile 有对应 ARG、copy_entries 可解析、引擎导出契约
#   t2 全链离线内容寻址哈希：hash.sh 逐层产出 <层>-<hash12> 并落 state（模拟 build-layer 状态）
#   t3 内容寻址敏感性：上游层哈希变化必须级联下游（final 哈希不得复用旧值）
# =============================================================================
SOL="solutions/mcp-gw"
CHAIN=(base runtime gerrit atlassian github jenkins final)

setup() {
  # bats 版本兼容（docs/16 §7.4）：不依赖 BATS_TEST_FILENAME（1.2.1 无，回退 BASH_SOURCE）。
  # 本文件 ROOT 口径=仓根（清单/引擎以仓根定位），与 run-tests.sh 注入的方案根不同，故独立重推
  local _src="${BATS_TEST_FILENAME:-${BASH_SOURCE[0]}}"
  ROOT="$(cd "$(dirname "$_src")/../../.." && pwd)"
  [ -d "$ROOT/common/layered-image-build" ] || ROOT="$PWD"
  # shellcheck disable=SC2034
  Y="${ROOT}/${SOL}/layered/config/layers.yaml"
  # shellcheck disable=SC2034
  HASH="${ROOT}/common/layered-image-build/scripts/hash.sh"
  # shellcheck disable=SC2034
  STATE="${ROOT}/${SOL}/layered/state/layers.json"
  # shellcheck disable=SC1091
  . "${ROOT}/common/layered-image-build/scripts/lib.sh"
  mkdir -p "$(dirname "${STATE}")"
  echo '{}' > "${STATE}"
}

teardown() { rm -f "${STATE}"; }

@test "[layered] t1 结构：清单头与七层声明、Dockerfile 实存" {
  grep -q '^version: 2$' "${Y}"
  grep -q '^solution: mcp-gw$' "${Y}"
  grep -q '^image: mcp-gw$' "${Y}"
  grep -qF 'chain: [base, runtime, gerrit, atlassian, github, jenkins, final]' "${Y}"
  local l df
  for l in "${CHAIN[@]}"; do
    grep -q "^${l}:$" "${Y}"
    df="$(sed -n "/^${l}:$/,/^[a-z]/p" "${Y}" | grep -m1 '^  dockerfile: ' | sed 's/^  dockerfile: *//; s/"//g')"
    [ -n "${df}" ]
    [ -f "${ROOT}/${SOL}/${df}" ]
  done
}

@test "[layered] t1b 内部链 from_layer/from_arg 成对；base 无上游引用" {
  sed -n "/^runtime:$/,/^[a-z]/p" "${Y}" | grep -q '^  from_layer: base$'
  sed -n "/^runtime:$/,/^[a-z]/p" "${Y}" | grep -q '^  from_arg: BASE_REF$'
  local pair
  for pair in gerrit atlassian github jenkins final; do
    sed -n "/^${pair}:$/,/^[a-z]/p" "${Y}" | grep -q '^  from_layer: runtime$'
    sed -n "/^${pair}:$/,/^[a-z]/p" "${Y}" | grep -q '^  from_arg: RUNTIME_REF$'
  done
  ! sed -n '/^base:$/,/^[a-z]/p' "${Y}" | grep -q '^  from_layer:'
}

@test "[layered] t1c args 键大写且 Dockerfile 声明对应 ARG" {
  local l aline key df
  for l in "${CHAIN[@]}"; do
    df="$(sed -n "/^${l}:$/,/^[a-z]/p" "${Y}" | grep -m1 '^  dockerfile: ' | sed 's/^  dockerfile: *//; s/"//g')"
    while IFS= read -r aline; do
      [ -n "${aline}" ] || continue
      aline="${aline#"${aline%%[! ]*}"}"
      key="${aline%%:*}"
      [[ "${key}" =~ ^[A-Z][A-Z0-9_]*$ ]]
      grep -q "ARG ${key}" "${ROOT}/${SOL}/${df}"
    done < <(sed -n "/^${l}:$/,/^[a-z]/p" "${Y}" | sed -n '/^  args:$/,/^  [a-z]/p' | grep -E '^    [A-Z]')
  done
}

@test "[layered] t1d copy_entries 均解析到实存文件/目录" {
  local ce
  while IFS= read -r ce; do
    ce="${ce#*- }"; ce="${ce//\"/}"
    [ -e "${ROOT}/${SOL}/${ce}" ]
  done < <(grep -E '^    - ' "${Y}")
}

@test "[layered] t1e 引擎导出契约：站层镜像含 /opt/mcp/<层名>，final 经 ctx/plugins 摘取" {
  # 引擎 extra_from 对本方案层执行 docker cp <镜像>:/opt/mcp/<层名> → ctx/plugins/<层名>，
  # 站层镜像自身只需含导出路径（mcp-suite 同款口径）；final 以 COPY plugins/<站>/ 聚合。
  local l
  for l in gerrit atlassian github jenkins; do
    grep -q "/opt/mcp/${l}" "${ROOT}/${SOL}/dockerfiles/Dockerfile.${l}"
    grep -Eq "COPY plugins/${l}/ +/opt/mcp/${l}/" "${ROOT}/${SOL}/dockerfiles/Dockerfile.final"
  done
  grep -q 'extra_from:' "${Y}"
}

@test "[layered] t2 全链离线内容寻址哈希（hash.sh，无 docker/无网络）" {
  # hash.sh 签名：<方案ID> <层名>（引擎按自身位置定位 solutions/<方案ID>/layered/config/layers.yaml）
  local l tag
  for l in "${CHAIN[@]}"; do
    tag="$(bash "${HASH}" "mcp-gw" "${l}")"
    [[ "${tag}" =~ ^${l}-[0-9a-f]{12}$ ]]
    layered_state_set "${l}_hash" "${tag}"
  done
}

@test "[layered] t3 内容寻址敏感性：上游哈希变化级联下游" {
  local l tag
  for l in "${CHAIN[@]}"; do
    tag="$(bash "${HASH}" "mcp-gw" "${l}")"
    layered_state_set "${l}_hash" "${tag}"
  done
  local before; before="$(bash "${HASH}" "mcp-gw" "final")"
  # 模拟 gerrit 层重建（新内容哈希）→ final 必须随之变化（不得复用旧产物）
  layered_state_set "gerrit_hash" "gerrit-ffffffffffff"
  local after; after="$(bash "${HASH}" "mcp-gw" "final")"
  [ "${after}" != "${before}" ]
  [[ "${after}" =~ ^final-[0-9a-f]{12}$ ]]
}
