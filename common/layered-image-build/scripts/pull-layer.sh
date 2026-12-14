#!/usr/bin/env bash
# =============================================================================
# pull-layer.sh —— 拉取指定层/别名并校验 RepoDigest（IMG-LAYER-002）
# 版本：v1.0 · 2026-12-10 · 维护人：zeek.zhao
# 用法: pull-layer.sh <方案ID> <层>[:<hash|别名|完整标签>]   默认滚动别名
# =============================================================================
set -euo pipefail
ENGINE_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${ENGINE_SCRIPTS}/lib.sh"

SOL="${1:?usage: pull-layer.sh <solution-id> <layer>[:ref]}"
arg="${2:?usage: pull-layer.sh <solution-id> <layer>[:ref]}"
layered_init "${SOL}"
layer="${arg%%:*}"; ref="${arg#*:}"; [ "${ref}" = "${arg}" ] && ref=""
case "${layer}:${ref}" in
  "${layer}":)          ref="${layer}" ;;          # 默认滚动别名
  "${layer}":*)         ref="${layer}-${ref#*:}" ;; # 内容标签
esac
tag="${IMAGE_FULL}:${ref}"
echo "[pull] ${tag}"
docker pull "${tag}"
digests="$(docker image inspect "${tag}" --format '{{join .RepoDigests "\n"}}')"
echo "${digests}" | grep -q "^${REG_FULL}/" || {
  echo "[pull][FATAL] RepoDigests 未含 ${REG_FULL}: ${digests}"
  layered_log "pull" "FAIL ${tag}"; exit 1; }
echo "[pull] digest 校验通过: $(echo "${digests}" | head -1)"
layered_log "pull" "OK ${tag} digest=$(echo "${digests}" | head -1 | awk -F@ '{print $2}')"
