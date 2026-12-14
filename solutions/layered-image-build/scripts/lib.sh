#!/usr/bin/env bash
# =============================================================================
# lib.sh —— layered-image-build 共享库（IMG-LAYER-002）
# 版本：v1.0 · 2026-12-10 · 维护人：zeek.zhao
# 职责：仓根/方案路径推导、layers.yaml v2 清单解析、copy_entries 解析、
#       state/history 路径与日志。被 hash.sh / build-layer.sh / pull-layer.sh /
#       rollback.sh / tag-retention.sh source，不直接执行。
# 约定（layers.yaml v2 schema，见 ../config/schema-layers.yaml）：
#   version: 2
#   solution: devbox-ssh            # 方案 ID（= solutions/<solution>/）
#   image: devbox-ssh               # 唯一 GHCR 镜像名，各层以 tag 变体区分
#   chain: [core, toolchain, base, ssh]
#   <layer>:
#     dockerfile: dockerfiles/Dockerfile.core     # 方案目录相对
#     from_layer: core             # 上游层（其内容 tag 经 from_arg 注入）
#     from_arg: CORE_REF           # 上游 FROM ARG 名（顶层 Dockerfile ARG 默认值必须存在）
#     args: {K: V, ...}            # 参与哈希并显式传给 build 的 ARG
#     copy_entries: [路径, ...]    # 哈希 + 构建上下文；三种前缀：
#       solutions/<sol>/… → 仓根；context/…|state/… → 方案 layered/；其余 → 方案目录
#       context/ 下 *.crt 另注入 <ctx>/.buildctx/ca/（企业 CA 口径）
# =============================================================================
# 防止重复 source
[ -n "${LIB_LAYERED_LOADED:-}" ] && return 0 2>/dev/null || true
LIB_LAYERED_LOADED=1

layered_engine_root() {
  cd "$(dirname "${BASH_SOURCE[1]}")/.." && pwd
}

layered_init() { # layered_init <SOL>  → 设置 SOL_DIR/LAYERS_YAML/STATE/HIST/CTXROOT
  local sol="${1:?usage: layered_init <solution-id>}"
  local engine_scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  SRC_REPO="${SRC_REPO:-$(cd "${engine_scripts}/../../.." && pwd)}"   # solutions/layered-image-build/scripts → 仓根 3 级
  SOL_DIR="${SRC_REPO}/solutions/${sol}"
  [ -d "${SOL_DIR}" ] || { echo "[lib][FATAL] 方案目录不存在: ${SOL_DIR}" >&2; return 1; }
  LAYERED_DIR="${SOL_DIR}/layered"
  LAYERS_YAML="${LAYERED_DIR}/config/layers.yaml"
  [ -f "${LAYERS_YAML}" ] || { echo "[lib][FATAL] 清单不存在: ${LAYERS_YAML}" >&2; return 1; }
  STATE_DIR="${LAYERED_DIR}/state"; STATE="${STATE_DIR}/layers.json"; HIST="${STATE_DIR}/history.log"
  CTXROOT="${LAYERED_DIR}/context"
  REG_FULL="${REG_FULL:-ghcr.io/zeek-zhao}"
  IMAGE="$(layered_scalar meta image)"
  [ -n "${IMAGE}" ] || { echo "[lib][FATAL] 清单缺 image 字段" >&2; return 1; }
  IMAGE_FULL="${REG_FULL}/${IMAGE}"
  FORCE="${FORCE:-0}"; KEEP="${KEEP:-3}"
  mkdir -p "${STATE_DIR}"
  command -v jq >/dev/null || { echo "[lib][FATAL] 需要 jq" >&2; return 1; }
}

# ---- YAML 解析（两层缩进、简单标量/列表；与 schema-layers.yaml 对齐）----
layered_list() { # layered_list <段名>  → 段下 "  - item" 列表
  awk -v sec="$1" '
    /^[A-Za-z_][0-9A-Za-z_]*:/ { insec = ($0 ~ "^"sec":") }
    insec && /^  +- / { sub(/^  +- /,""); print }
  ' "${LAYERS_YAML}"
}

layered_scalar() { # layered_scalar <段名|meta> <key>  → 顶层/段内 "key: 值"
  local sec="$1" key="$2"
  if [ "${sec}" = "meta" ]; then
    # 顶层标量区：仅 version/solution/image 三键，遇 chain（首个列表段）即止
    awk -v key="$key" '
      /^chain:/ { exit }
      /^[a-zA-Z_]+:/ && !/^version:/ && !/^solution:/ && !/^image:/ { exit }
      $0 ~ "^"key": *" { sub("^"key": *",""); gsub(/ +#.*$/,""); gsub(/^"/,""); gsub(/[",]$/,""); gsub(/[ \t]+$/,""); print; exit }
    ' "${LAYERS_YAML}"
  else
    awk -v sec="$sec" -v key="$key" '
      /^[A-Za-z_][0-9A-Za-z_]*:/ { insec = ($0 ~ "^"sec":") }
      insec && $0 ~ "^  "key": *" {
        sub("^  "key": *",""); gsub(/ +#.*$/,""); gsub(/^"/,""); gsub(/[",]$/,""); gsub(/[ \t]+$/,""); print; exit }
    ' "${LAYERS_YAML}"
  fi
}

layered_chain() { # 输出构建顺序的层名列表（chain: [a, b, c] 内联流式列表）
  awk '/^chain:/ { sub(/^chain: *\[/,""); sub(/\].*$/,""); gsub(/[ \t]+/,""); gsub(/,/,"\n"); print }' \
    "${LAYERS_YAML}" | grep -v '^$'
}

layered_arg_keys() { # layered_arg_keys <层>  → args 段的大写键名（含值行，供哈希段整体摘要）
  awk -v sec="$1" '
    /^[A-Za-z_][0-9A-Za-z_]*:/ { insec = ($0 ~ "^"sec":") }
    insec && /^  args:/ { args=1; next }
    insec && args && /^  [A-Za-z_][0-9A-Za-z_]*:/ { args=0 }
    insec && args && /^    [A-Za-z_][0-9A-Za-z_]*:/ { sub(/^    /,""); print }
  ' "${LAYERS_YAML}"
}

layered_arg_value() { # layered_arg_value <层> <键>  → 单个 ARG 值
  awk -v sec="$1" -v key="$2" '
    /^[A-Za-z_][0-9A-Za-z_]*:/ { insec = ($0 ~ "^"sec":") }
    insec && /^  args:/ { args=1; next }
    insec && args && /^  [A-Za-z_][0-9A-Za-z_]*:/ { args=0 }
    insec && args && $0 ~ "^    "key": *" {
      sub("^    "key": *",""); gsub(/ +#.*$/,""); gsub(/^"/,""); gsub(/[",]$/,""); gsub(/[ \t]+$/,""); print; exit }
  ' "${LAYERS_YAML}"
}

layered_copy_entries() { # layered_copy_entries <层>  → copy_entries 列表（剥注释/尾空格）
  awk -v sec="$1" '
    /^[A-Za-z_][0-9A-Za-z_]*:/ { insec = ($0 ~ "^"sec":") }
    insec && /^  copy_entries:/ { ce=1; next }
    insec && ce && /^  [a-zA-Z_]+:/ { ce=0 }
    insec && ce && /^    +- / { sub(/^    +- /,""); sub(/ +#.*$/,""); gsub(/[ \t]+$/,""); gsub(/^"/,""); gsub(/"$/,""); print }
  ' "${LAYERS_YAML}"
}

layered_from_layer() { layered_scalar "$1" from_layer; }
layered_extra_from_keys() { # <层> → extra_from 映射的 ARG 名列表（映射序）
  awk -v sec="$1" '
    /^[A-Za-z_][0-9A-Za-z_]*:/ { insec = ($0 ~ "^"sec":") }
    insec && /^  extra_from:/ { ef=1; next }
    insec && ef && /^  [a-zA-Z_]+:/ { ef=0 }
    insec && ef && /^    [A-Za-z_][0-9A-Za-z_]*:/ { sub(/^    /,""); sub(/:.*/,""); print }
  ' "${LAYERS_YAML}"
}
layered_extra_from_value() { # <层> <arg> → 目标（本方案层名，或含 / 的外部镜像引用）
  awk -v sec="$1" -v key="$2" '
    /^[A-Za-z_][0-9A-Za-z_]*:/ { insec = ($0 ~ "^"sec":") }
    insec && /^  extra_from:/ { ef=1; next }
    insec && ef && /^  [a-zA-Z_]+:/ { ef=0 }
    insec && ef && $0 ~ "^    "key": *" { sub("^    "key": *",""); gsub(/ +#.*$/,""); gsub(/^"/,""); gsub(/[",]$/,""); gsub(/[ \t]+$/,""); print; exit }
  ' "${LAYERS_YAML}"
}
extra_from_ref() { # extra_from_ref <层> <目标> → FROM/COPY--from 完整引用（本方案层→内容 tag；外部→@digest 固定）
  local layer="$1" v="$2" d
  case "${v}" in
    */*)
      d="$(external_digest "${v}")" || { echo "[lib][FATAL] extra_from 外部上游不可达: ${v}" >&2; return 1; }
      printf '%s@%s\n' "${v}" "${d}" ;;
    *)  printf '%s\n' "$(layered_content_tag "${v}")" ;;
  esac
}
layered_from_arg()   { layered_scalar "$1" from_arg; }
layered_from_external() { layered_scalar "$1" from_external; }   # 如 devbox:ssh
layered_dockerfile() { layered_scalar "$1" dockerfile; }

external_digest() { # external_digest <完整镜像引用> → sha256:…（raw manifest 内容摘要；5×20s 重试——上游 CI 并发刚推完 tag 可能短暂未同步）
  local d i
  local empty_digest; empty_digest="$(printf '' | sha256sum | awk '{print $1}')"
  for i in 1 2 3 4 5; do
    d="$(docker buildx imagetools inspect "$1" --raw 2>/dev/null | sha256sum | awk '{print $1}')"
    # 空 manifest 会得到空串的 sha256（e3b0c442…b855）——必须视为不可达，否则 FROM 引用悬空
    if [ -n "${d}" ] && [ "${d}" != "${empty_digest}" ]; then
      printf 'sha256:%s\n' "${d}"; return 0
    fi
    echo "[lib] 上游清单暂不可达（第 ${i}/5 次，20s 后重试）：$1" >&2
    sleep 20
  done
  return 1
}

upstream_from_value() { # upstream_from_value <层> → FROM 引用（外部摘要固定 / 上游内容 tag 完整引用）
  local layer="$1" ext fl tag d
  ext="$(layered_from_external "${layer}")"
  if [ -n "${ext}" ]; then
    case "${ext}" in
      */*) ref="${ext}" ;;
      *)   ref="${REG_FULL%/}/${ext}" ;;
    esac
    d="$(external_digest "${ref}")" || { echo "[lib][FATAL] 外部上游不可达: ${ref}" >&2; return 1; }
    printf '%s@%s\n' "${ref}" "${d}"
    return 0
  fi
  fl="$(layered_from_layer "${layer}")"
  [ -n "${fl}" ] || return 0
  printf '%s\n' "$(layered_content_tag "${fl}")"   # 完整引用（含 REG_FULL/image 前缀）
}

# resolve_entry <entry> → 绝对路径（三种前缀，见文件头约定）
layered_resolve_entry() {
  local e="$1"
  case "${e}" in
    solutions/*) echo "${SRC_REPO}/${e}" ;;
    context/*|state/*) echo "${LAYERED_DIR}/${e}" ;;
    *) echo "${SOL_DIR}/${e}" ;;
  esac
}

# ctx_dest <entry> → 构建上下文内的相对目标路径（剥 solutions/<sol>/ 前缀）
layered_ctx_dest() {
  local e="$1"
  echo "${e#solutions/${SOL}/}"
}

# inject_ca <ctx目录> —— layered/context/ca/*.crt → <ctx>/.buildctx/ca/（存在才注入）
layered_inject_ca() {
  local ctx="$1"
  mkdir -p "${ctx}/.buildctx/ca"
  if compgen -G "${CTXROOT}/ca/*.crt" >/dev/null 2>&1; then
    cp "${CTXROOT}/ca/"*.crt "${ctx}/.buildctx/ca/"
    echo "[lib] 注入私有 CA: $(ls "${CTXROOT}/ca/"*.crt | xargs -n1 basename | tr '\n' ' ')"
  fi
}

layered_state_get() { jq -r ".$1 // empty" "${STATE}" 2>/dev/null || true; }
layered_state_set() { # <key> <value>
  jq --arg k "$1" --arg v "$2" '.[$k] = $v' "${STATE}" > "${STATE}.tmp" && mv "${STATE}.tmp" "${STATE}"
}
layered_log() { printf '%s | %s | %s\n' "$(date -u +%FT%TZ)" "$1" "$2" >> "${HIST}"; }

layered_content_tag() { # <层> → IMAGE_FULL:<layer>-<hash12>（读 state）
  local h; h="$(layered_state_get "${1}_hash")"
  [ -n "${h}" ] || { echo "[lib][FATAL] state 无 ${1}_hash（先跑 hash/build）" >&2; return 1; }
  echo "${IMAGE_FULL}:${1}-${h}"
}

layered_remote_has() { docker manifest inspect "$1" >/dev/null 2>&1; }
