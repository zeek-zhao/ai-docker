#!/usr/bin/env bash
# rollback.sh —— IMG-LAYER-001 失败回滚：把 <layer> 别名重新指向上一成功哈希（README §8）
# 用法: rollback.sh <base|ssh>
# 前提：state/history.log 中存在上一成功记录；旧内容标签镜像仍在 registry（不删除）。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REG_FULL="${REG_FULL:-ghcr.io/zeek-zhao}"; IMAGE="${IMAGE:-dvbox-ssh}"
IMAGE_FULL="${REG_FULL}/${IMAGE}"
HIST="${ROOT}/state/history.log"
LAYER="${1:?usage: rollback.sh <base|ssh>}"

# 上一成功内容标签（从 history 倒序找该层最近一条 BUILD+PUSH OK / SKIP remote-exists）
prev="$(grep " | ${LAYER} | \(BUILD+PUSH OK\|SKIP remote-exists\)" "${HIST}" 2>/dev/null | tail -1 \
        | awk '{for(i=1;i<=NF;i++) if ($i ~ /'"${IMAGE_FULL}"':/) print $i}' | tail -1)"
[ -n "${prev}" ] || { echo "[rollback][FATAL] history 中无 ${LAYER} 的成功记录"; exit 1; }
echo "[rollback] ${LAYER} 别名回退 → ${prev}"

case "${LAYER}" in
  base)   alias_tag="${IMAGE_FULL}:base" ;;
  ssh)   alias_tag="${IMAGE_FULL}:ssh" ;;
esac
docker pull -q "${prev}" >/dev/null
docker tag "${prev}" "${alias_tag}"
docker push "${alias_tag}"
echo "$(date -u +%FT%TZ) | rollback | OK ${LAYER} -> ${prev}" >> "${HIST}"
echo "[rollback] 完成"
