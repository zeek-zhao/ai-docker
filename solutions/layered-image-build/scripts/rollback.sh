#!/usr/bin/env bash
# =============================================================================
# rollback.sh —— 失败回滚：把 <层> 滚动别名重新指向上一成功内容标签（IMG-LAYER-002）
# 版本：v1.0 · 2026-12-10 · 维护人：zeek.zhao
# 用法: rollback.sh <方案ID> <层>
# 前提：state/history.log 有该层成功记录；旧内容标签仍在 registry（不删除）。
# =============================================================================
set -euo pipefail
ENGINE_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${ENGINE_SCRIPTS}/lib.sh"

SOL="${1:?usage: rollback.sh <solution-id> <layer>}"
LAYER="${2:?usage: rollback.sh <solution-id> <layer>}"
layered_init "${SOL}"

prev="$(grep " | ${LAYER} | \(BUILD+PUSH OK\|SKIP remote-exists\)" "${HIST}" 2>/dev/null | tail -1 \
        | awk '{for(i=1;i<=NF;i++) if ($i ~ /'"${IMAGE_FULL}"':/) print $i}' | tail -1)"
[ -n "${prev}" ] || { echo "[rollback][FATAL] history 中无 ${LAYER} 的成功记录"; exit 1; }
echo "[rollback] ${LAYER} 别名回退 → ${prev}"
docker pull -q "${prev}" >/dev/null
docker tag "${prev}" "${IMAGE_FULL}:${LAYER}"
docker push "${IMAGE_FULL}:${LAYER}"
layered_log "rollback" "OK ${LAYER} -> ${prev}"
echo "[rollback] 完成"
