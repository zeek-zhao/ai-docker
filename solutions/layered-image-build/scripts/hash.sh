#!/usr/bin/env bash
# =============================================================================
# hash.sh —— 分层内容哈希（清单驱动 · IMG-LAYER-002）
# 版本：v1.0 · 2026-12-10 · 维护人：zeek.zhao
# 用法: hash.sh <方案ID> <层名>    输出: "<layer>-<hash12>"
# 口径（与 devbox v1 等价，泛化为清单驱动）：
#   输入 = ①层 Dockerfile 内容 ②args 段整体摘要 ③上游层当前内容 tag（from_layer）
#          ④copy_entries 逐项（文件/目录树，相对路径+内容）
#   对每项输出 "sha256  <display>"，按 display 排序后取整体 sha256 前 12 位。
# =============================================================================
set -euo pipefail
ENGINE_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${ENGINE_SCRIPTS}/lib.sh"

SOL="${1:?usage: hash.sh <solution-id> <layer>}"
LAYER="${2:?usage: hash.sh <solution-id> <layer>}"
layered_init "${SOL}"
DOCKERFILE="$(layered_dockerfile "${LAYER}")"
[ -n "${DOCKERFILE}" ] || { echo "[hash][FATAL] 清单 ${LAYER} 缺 dockerfile" >&2; exit 1; }

# hash_one <display> <绝对路径> / hash_tree <display> <绝对目录>
hash_one() {
  local disp="$1" p="$2"
  [ -f "${p}" ] || { echo "[hash][FATAL] 输入不存在: ${disp} -> ${p}" >&2; exit 1; }
  printf '%s\0' "${disp}" | cat - "${p}" | sha256sum | awk '{print $1"  '"${disp}"'"}'
}
hash_tree() {
  local disp="$1" p="$2"
  [ -d "${p}" ] || { echo "[hash][FATAL] 目录不存在: ${disp} -> ${p}" >&2; exit 1; }
  ( cd "${p}" && find . -type f \
      ! -path '*/.git/*' ! -path '*/node_modules/*' ! -name '.DS_Store' \
      ! -name '*.tmp' ! -name '*~' ! -name '.gitkeep' -print0 ) \
   | while IFS= read -r -d '' f; do hash_one "${disp}/${f#./}" "${p}/${f#./}"; done
}

tmp="$(mktemp)"; trap 'rm -f "${tmp}"' EXIT

# ① 层 Dockerfile
hash_one "${DOCKERFILE}" "${SOL_DIR}/${DOCKERFILE}" >> "${tmp}"
# ② args 段整体摘要（键值行原文，键序即清单序——变更任一 ARG 即变哈希）
layered_arg_keys "${LAYER}" | sha256sum | awk '{print $1"  layers.yaml:'"${LAYER}"'.args"}' >> "${tmp}"
# ③ 上游（同方案层链 → 内容 tag；跨方案 → 外部引用@digest，均进哈希）
FROM_EXT="$(layered_from_external "${LAYER}")"
FROM_LAYER="$(layered_from_layer "${LAYER}")"
if [ -n "${FROM_EXT}" ]; then
  UP_REF="$(upstream_from_value "${LAYER}")"
  printf '%s' "${UP_REF}" | sha256sum | awk '{print $1"  from-external:'"${FROM_EXT}"'"}' >> "${tmp}"
elif [ -n "${FROM_LAYER}" ]; then
  FROM_TAG="$(layered_content_tag "${FROM_LAYER}")"
  printf '%s' "${FROM_TAG}" | sha256sum | awk '{print $1"  from-tag:'"${FROM_LAYER}"'"}' >> "${tmp}"
fi
# ③.5 extra_from（多上游 COPY --from：本方案层内容 tag / 外部引用@digest 进哈希）
while IFS= read -r xk; do
  [ -n "${xk}" ] || continue
  xv="$(layered_extra_from_value "${LAYER}" "${xk}")"
  xref="$(extra_from_ref "${LAYER}" "${xv}")"
  printf '%s' "${xref}" | sha256sum | awk '{print $1"  extra-from:'"${xk}"':'"${xv}"'"}' >> "${tmp}"
done < <(layered_extra_from_keys "${LAYER}")
# ④ copy_entries
while IFS= read -r e; do
  [ -n "${e}" ] || continue
  p="$(layered_resolve_entry "${e}")"
  if [ -d "${p}" ]; then hash_tree "${e}" "${p}" >> "${tmp}"; else hash_one "${e}" "${p}" >> "${tmp}"; fi
done < <(layered_copy_entries "${LAYER}")

sort -k2 "${tmp}" | awk '{print $1}' | sha256sum | awk -v L="${LAYER}" '{print L"-"substr($1,1,12)}'
