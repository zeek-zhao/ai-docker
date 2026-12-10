#!/usr/bin/env bash
# rollback.sh —— IMG-LAYER-001 失败回滚：把 <layer> 别名重新指向上一成功哈希（README §8）
# 用法: rollback.sh <base|config|dsh>
# 前提：state/history.log 中存在上一成功记录；旧内容标签镜像仍在 registry（不删除）。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REG_FULL="${REG_FULL:-ghcr.io/zeekzhao}"; IMAGE="${IMAGE:-devbox}"
IMAGE_FULL="${REG_FULL}/${IMAGE}"
HIST="${ROOT}/state/history.log"
LAYER="${1:?usage: rollback.sh <base|config|dsh>}"

# 上一成功内容标签（从 history 倒序找该层最近一条 BUILD+PUSH OK / SKIP remote-exists）
prev="$(grep " | ${LAYER} | \(BUILD+PUSH OK\|SKIP remote-exists\)" "${HIST}" 2>/dev/null | tail -1 \
        | awk '{for(i=1;i<=NF;i++) if ($i ~ /'"${IMAGE_FULL}"':/) print $i}' | tail -1)"
[ -n "${prev}" ] || { echo "[rollback][FATAL] history 中无 ${LAYER} 的成功记录"; exit 1; }
echo "[rollback] ${LAYER} 别名回退 → ${prev}"

case "${LAYER}" in
  base)   alias_tag="${IMAGE_FULL}:base" ;;
  config) alias_tag="${IMAGE_FULL}:config" ;;
  dsh)
    v="$(docker run --rm "${prev}" sh -c '. /opt/devbox/dsh-version.env && echo $DSH_VERSION')"
    docker pull -q "${prev}" >/dev/null
    docker tag "${prev}" "${IMAGE_FULL}:dsh"; docker push "${IMAGE_FULL}:dsh"
    docker tag "${prev}" "${IMAGE_FULL}:dsh-v${v}"; docker push "${IMAGE_FULL}:dsh-v${v}"
    echo "[rollback] dsh 别名已回退（dsh / dsh-v${v}）"
    echo "$(date -u +%FT%TZ) | rollback | OK dsh -> ${prev}" >> "${HIST}"; exit 0 ;;
esac
docker pull -q "${prev}" >/dev/null
docker tag "${prev}" "${alias_tag}"
docker push "${alias_tag}"
echo "$(date -u +%FT%TZ) | rollback | OK ${LAYER} -> ${prev}" >> "${HIST}"
echo "[rollback] 完成"
