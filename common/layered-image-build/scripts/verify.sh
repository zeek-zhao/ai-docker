#!/usr/bin/env bash
# =============================================================================
# verify.sh —— 引擎侧验证分发器（IMG-LAYER-002）
# 用法: verify.sh <方案ID> <层|all>
# 方案自带 layered/verify.sh <层> <内容标签> 时逐层委托；无则跳过（结构层）。
# =============================================================================
set -euo pipefail
ENGINE_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${ENGINE_SCRIPTS}/lib.sh"

SOL="${1:?usage: verify.sh <solution-id> <layer|all>}"
LAYER="${2:-all}"
layered_init "${SOL}"
[ -f "${LAYERED_DIR}/verify.sh" ] || { echo "[verify] 方案无 verify.sh，跳过"; exit 0; }

rc=0
run_one() {
  local l="$1" tag
  tag="$(layered_content_tag "${l}")" || { echo "[verify][${l}] state 无哈希"; rc=1; return; }
  bash "${LAYERED_DIR}/verify.sh" "${l}" "${tag}" || rc=1
}
if [ "${LAYER}" = "all" ]; then
  while IFS= read -r l; do run_one "${l}"; done < <(layered_chain)
else
  run_one "${LAYER}"
fi
exit "${rc}"
