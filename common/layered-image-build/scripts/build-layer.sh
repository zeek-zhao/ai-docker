#!/usr/bin/env bash
# =============================================================================
# build-layer.sh —— 分层构建主循环（清单驱动 · IMG-LAYER-002）
# 版本：v1.0 · 2026-12-10 · 维护人：zeek.zhao
# 用法: build-layer.sh <方案ID> <层名|all>
# 口径：①按 chain 顺序逐层；②哈希 → 远程内容标签命中即 SKIP（校准别名）；
#       ③未命中则组装上下文（copy_entries + 私有 CA 注入）→ docker build
#         （上游层内容 tag 经 from_arg 注入，禁浮动别名）→ verify → push 内容标签
#       ④内容标签 push 成功后才推滚动别名（原子性）。
#       ⑤末层滚动别名成功后推 latest（v28-P0'：与 devbox-ssh/mcp-gw 五仓口径对齐；
#         门禁=ALIAS_PUSH=1 且 LATEST_PUSH=1（默认 1）。清单 image 指向 mirror-sync
#         管理仓（如 magpie-gw/layered 的 image:magpie）时调用侧必须显式 LATEST_PUSH=0
#         防竞速覆盖——mirror 包 latest/stable 归 mirror-sync 专属）。
# 环境变量：FORCE=1 强制重建；REG_FULL 覆盖仓库目标；GH_TOKEN 供 --secret；
#           ALIAS_PUSH=0 分支通道（只落内容标签）；LATEST_PUSH=0 关闭 latest 滚动。
# =============================================================================
set -euo pipefail
ENGINE_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${ENGINE_SCRIPTS}/lib.sh"

SOL="${1:?usage: build-layer.sh <solution-id> <layer|all>}"
LAYER="${2:-all}"
layered_init "${SOL}"
[ -s "${STATE}" ] || echo '{}' > "${STATE}"

remote_skip() { # $1=内容标签
  if [ "${FORCE}" != "1" ] && layered_remote_has "$1"; then
    echo "[build-layer] 远程已存在同内容镜像，跳过构建：$1"
    docker pull -q "$1" >/dev/null 2>&1 || true
    layered_log "${LAYER_CUR}" "SKIP remote-exists $1"
    return 0
  fi
  return 1
}

assemble_ctx() { # assemble_ctx <层> <ctx目录> —— copy_entries 进上下文 + CA 注入
  local layer="$1" ctx="$2" e p dest
  mkdir -p "${ctx}"
  layered_inject_ca "${ctx}"
  while IFS= read -r e; do
    [ -n "${e}" ] || continue
    case "${e}" in state/*) continue ;; esac   # state/ 是引擎状态，不进上下文；context/ 参与 hash 且需真实 COPY 进镜像（mcp-suite 起两类都用）
    p="$(layered_resolve_entry "${e}")"
    [ -e "${p}" ] || { echo "[build-layer][FATAL] copy_entries 不存在: ${e} -> ${p}" >&2; exit 1; }
    dest="${ctx}/$(layered_ctx_dest "${e}")"
    mkdir -p "$(dirname "${dest}")"
    cp -a "${p}" "${dest}"
  done < <(layered_copy_entries "${layer}")
}

build_one() {
  local layer="$1" h tag dockerfile from_layer from_arg
  LAYER_CUR="${layer}"
  h="$(bash "${ENGINE_SCRIPTS}/hash.sh" "${SOL}" "${layer}")"
  h="${h#"${layer}"-}"
  layered_state_set "${layer}_hash" "${h}"
  tag="$(layered_content_tag "${layer}")"
  layered_state_set "${layer}_tag" "${tag}"   # SKIP/构建两条路径都要写 state（别名步骤读 .<layer>.tag）
  dockerfile="$(layered_dockerfile "${layer}")"
  [ -f "${SOL_DIR}/${dockerfile}" ] || { echo "[build-layer][FATAL] Dockerfile 不存在: ${dockerfile}" >&2; exit 1; }
  echo "[build-layer][${layer}] tag=${tag}"

  if remote_skip "${tag}"; then :; else
    ctx="$(mktemp -d /tmp/layered-ctx-${SOL}-${layer}.XXXXXX)"
    trap 'rm -rf "${ctx}"' EXIT
    assemble_ctx "${layer}" "${ctx}"
    from_layer="$(layered_from_layer "${layer}")"
    from_arg="$(layered_from_arg "${layer}")"
    bargs=( -f "${SOL_DIR}/${dockerfile}" -t "${tag}" )
    while IFS= read -r kv; do
      [ -n "${kv}" ] || continue
      k="${kv%%:*}"; v="$(layered_arg_value "${layer}" "${k}")"
      bargs+=( --build-arg "${k}=${v}" )
    done < <(layered_arg_keys "${layer}" | sed 's/:.*$//')
    if [ -n "${from_layer}" ] || [ -n "$(layered_from_external "${layer}")" ]; then
      [ -n "${from_arg}" ] || { echo "[build-layer][FATAL] ${layer}: from_layer/from_external 需配 from_arg" >&2; exit 1; }
      bargs+=( --build-arg "${from_arg}=$(upstream_from_value "${layer}")" )
    fi
    # extra_from：多上游 COPY --from（本方案层/外部镜像），arg=完整引用；本地预 pull 保证 COPY 可达
    while IFS= read -r xk; do
      [ -n "${xk}" ] || continue
      xv="$(layered_extra_from_value "${layer}" "${xk}")"
      xref="$(extra_from_ref "${layer}" "${xv}")"
      docker pull -q "${xref}" >/dev/null 2>&1 || true
      bargs+=( --build-arg "${xk}=${xref}" )
      # 本方案层导出（约定：插件层统一装 /opt/mcp/<层名>）→ ctx/plugins/<层名>；
      # 规避 buildkit 对多个 COPY --from=${ARG} 仅求值部分 ARG 的解析怪癖（4 上游实测第 4 个字面量残留）
      if [[ "${xv}" != */* ]]; then
        mkdir -p "${ctx}/plugins"
        cid="$(docker create "${xref}" 2>/dev/null)" && {
          docker cp "${cid}:/opt/mcp/${xv}" "${ctx}/plugins/${xv}" && \
            echo "[build-layer][${layer}] plugins 导出: ${xv} ← ${xref}";
          docker rm -f "${cid}" >/dev/null 2>&1 || true;
        } || echo "[build-layer][${layer}] WARN: ${xv} 导出失败（${xref}）" >&2
      fi
    done < <(layered_extra_from_keys "${layer}")
    if [ -n "${GH_TOKEN:-}" ]; then bargs+=( --secret id=gh_token,env=GH_TOKEN ); fi
    echo "[build-layer][${layer}] 构建（上下文 ${ctx}）"
    DOCKER_BUILDKIT=1 docker build "${bargs[@]}" "${ctx}"
    rm -rf "${ctx}"; trap - EXIT
    if [ -f "${LAYERED_DIR}/verify.sh" ]; then
      echo "[build-layer][${layer}] 构建完成，verify…"
      bash "${LAYERED_DIR}/verify.sh" "${layer}" "${tag}"
    fi
    docker push "${tag}"
    layered_log "${layer}" "BUILD+PUSH OK ${tag}"
  fi

  # 滚动别名（内容标签已就绪才推；ALIAS_PUSH=0 时跳过——feature 分支构建只落内容标签，不抢占 main 别名）
  if [ "${ALIAS_PUSH:-1}" = "1" ]; then
    docker pull -q "${tag}" >/dev/null 2>&1 || true
    docker tag "${tag}" "${IMAGE_FULL}:${layer}"
    docker push "${IMAGE_FULL}:${layer}"
    layered_log "${layer}" "ALIAS OK"
  else
    layered_log "${layer}" "ALIAS SKIP（ALIAS_PUSH=0，feature 分支）"
  fi

  # 末层时间戳快照（精确到分；保留策略见 tag-retention.sh KEEP=3）
  # 末层 latest 滚动别名（v28-P0'：与 devbox-ssh/mcp-gw 口径对齐，五仓 latest 统一；
  # LATEST_PUSH=0 显式关闭——如 layered 清单 image 指向 mirror-sync 管理仓时防竞速覆盖）
  _last="$(layered_chain | tail -1)"
  if [ "${layer}" = "${_last}" ] && [ "${LATEST_PUSH:-1}" = "1" ] && [ "${ALIAS_PUSH:-1}" = "1" ]; then
    docker tag "${tag}" "${IMAGE_FULL}:latest"
    docker push "${IMAGE_FULL}:latest"
    layered_log "${layer}" "LATEST OK"
  elif [ "${layer}" = "${_last}" ] && [ "${LATEST_PUSH:-1}" != "1" ]; then
    layered_log "${layer}" "LATEST SKIP（LATEST_PUSH=0）"
  fi
  if [ "${layer}" = "${_last}" ]; then
    _ts="$(date +%Y%m%d-%H%M)"
    docker tag "${tag}" "${IMAGE_FULL}:${layer}-${_ts}"
    docker push "${IMAGE_FULL}:${layer}-${_ts}"
    layered_log "${layer}" "TIMESTAMP OK ${layer}-${_ts}"
  fi
}

if [ "${LAYER}" = "all" ]; then
  while IFS= read -r l; do build_one "${l}"; done < <(layered_chain)
else
  known=0
  while IFS= read -r l; do [ "${l}" = "${LAYER}" ] && known=1; done < <(layered_chain)
  [ "${known}" = "1" ] || { echo "[build-layer][FATAL] 层 ${LAYER} 不在 chain 中" >&2; exit 1; }
  build_one "${LAYER}"
fi
echo "[build-layer] 完成"
