#!/usr/bin/env bats
# =============================================================================
# layered-schema.bats —— magpie-gw 分层构建清单离线校验（IMG-02 双接入，2026-12-15）
# 引擎 common/layered-image-build 无独立 schema 校验命令：本文件以引擎 lib.sh/hash.sh
# 实现三组离线断言（无 docker/无网络）：
#   t1 结构：清单头、双链、Dockerfile 实存、args 键大写且 Dockerfile 有对应 ARG、
#           copy_entries 可解析、上游摘要钉定格式、引擎导出契约
#   t2 全链离线内容寻址哈希：hash.sh 逐层产出 <层>-<hash12> 并落 state（模拟 build-layer 状态）
#   t3 内容寻址敏感性：plugins 层哈希变化必须级联 final（final 哈希不得复用旧值）
# =============================================================================
SOL="solutions/magpie-gw"
CHAIN=(plugins final)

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

@test "[layered] t1 结构：清单头与双链声明、Dockerfile 实存、无 from_layer（上游走 args 摘要钉）" {
  grep -q '^version: 2$' "${Y}"
  grep -q '^solution: magpie-gw$' "${Y}"
  grep -q '^image: magpie$' "${Y}"
  grep -qF 'chain: [plugins, final]' "${Y}"
  grep -q '^plugins:$' "${Y}"
  grep -q '^final:$' "${Y}"
  [ -f "${ROOT}/${SOL}/dockerfiles/Dockerfile.plugins" ]
  [ -f "${ROOT}/${SOL}/dockerfiles/Dockerfile.final" ]
  # 引擎机制：清单不使用 from_layer（上游摘要经 args.UPSTREAM_REF 钉定，全链离线可哈希）
  ! grep -q '^  from_layer:' "${Y}"
  ! grep -q '^  from_arg:' "${Y}"
}

@test "[layered] t1b 上游摘要钉定与版本一致性（layers.yaml ↔ 引擎约定）" {
  # UPSTREAM_REF 必须是 digest 固定引用（sha256 64 位十六进制）
  grep -Eq '^    UPSTREAM_REF: "ghcr\.io/yetone/magpie@sha256:[0-9a-f]{64}"$' "${Y}"
  # MAGPIE_VER 与单文件版镜像闸门版本对齐（0.1.5951，源 mirrors.lock official_version）
  grep -q '^    MAGPIE_VER: "0.1.5951"$' "${Y}"
  # final 层声明 extra_from 摘取 plugins 层
  grep -q 'extra_from:' "${Y}"
  grep -q 'PLUGINS_LAYER_REF: plugins' "${Y}"
}

@test "[layered] t1c args 键大写且 Dockerfile 声明对应 ARG" {
  local l aline key df
  for l in "${CHAIN[@]}"; do
    df="$(sed -n "/^${l}:$/,/^[a-z]/p" "${Y}" | grep -m1 '^  dockerfile: ' | sed 's/^  dockerfile: *//; s/"//g')"
    [ -n "${df}" ]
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

@test "[layered] t1e 引擎导出契约：plugins 层产物 /opt/mcp/plugins，final 经 ctx/plugins 摘取" {
  # 引擎对本方案层 extra_from 执行 docker cp <镜像>:/opt/mcp/plugins → ctx/plugins/plugins
  grep -q '/opt/mcp/plugins' "${ROOT}/${SOL}/dockerfiles/Dockerfile.plugins"
  grep -Eq 'COPY plugins/plugins/ +/opt/magpie-seed/plugins' "${ROOT}/${SOL}/dockerfiles/Dockerfile.final"
}

@test "[layered] t2 全链离线内容寻址哈希（hash.sh，无 docker/无网络）" {
  # hash.sh 签名：<方案ID> <层名>（引擎按自身位置定位 solutions/<方案ID>/layered/config/layers.yaml）
  local l tag
  for l in "${CHAIN[@]}"; do
    tag="$(bash "${HASH}" "magpie-gw" "${l}")"
    [[ "${tag}" =~ ^${l}-[0-9a-f]{12}$ ]]
    layered_state_set "${l}_hash" "${tag}"
  done
}

@test "[layered] t3 内容寻址敏感性：plugins 哈希变化级联 final" {
  local l tag
  for l in "${CHAIN[@]}"; do
    tag="$(bash "${HASH}" "magpie-gw" "${l}")"
    layered_state_set "${l}_hash" "${tag}"
  done
  local before; before="$(bash "${HASH}" "magpie-gw" "final")"
  # 模拟 plugins 层重建（新内容哈希）→ final 必须随之变化（不得复用旧产物）
  layered_state_set "plugins_hash" "plugins-ffffffffffff"
  local after; after="$(bash "${HASH}" "magpie-gw" "final")"
  [ "${after}" != "${before}" ]
  [[ "${after}" =~ ^final-[0-9a-f]{12}$ ]]
}
