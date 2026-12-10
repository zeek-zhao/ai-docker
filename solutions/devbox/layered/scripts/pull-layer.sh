#!/usr/bin/env bash
# pull-layer.sh —— IMG-LAYER-001 拉取指定层/别名并校验 RepoDigest（README §7.4）
# 用法: pull-layer.sh <base|config|dsh>[:<hash|alias|完整标签>]   默认别名
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REG_FULL="${REG_FULL:-ghcr.io/zeekzhao}"; IMAGE="${IMAGE:-devbox}"
IMAGE_FULL="${REG_FULL}/${IMAGE}"
STATE="${ROOT}/state/layers.json"; HIST="${ROOT}/state/history.log"
arg="${1:?usage: pull-layer.sh <layer>[:<hash|alias>]}"; layer="${arg%%:*}"; ref="${arg#*:}"
[ "${ref}" = "${arg}" ] && ref=""
case "${layer}:${ref}" in
  base:)   ref="base" ;;
  config:) ref="config" ;;
  dsh:)    ref="dsh" ;;
  base:*|config:*) ref="${layer}-${ref#*:}" ;;
esac
tag="${IMAGE_FULL}:${ref}"
echo "[pull] ${tag}"
docker pull "${tag}"
# 校验：RepoDigests 存在且 registry 域一致
digests="$(docker image inspect "${tag}" --format '{{join .RepoDigests "\n"}}')"
echo "${digests}" | grep -q "^${REG_FULL}/" || {
  echo "[pull][FATAL] RepoDigests 未含 ${REG_FULL}: ${digests}"; echo "$(date -u +%FT%TZ) | pull | FAIL ${tag}" >> "${HIST}"; exit 1; }
echo "[pull] digest 校验通过: $(echo "${digests}" | head -1)"
echo "$(date -u +%FT%TZ) | pull | OK ${tag} digest=$(echo "${digests}" | head -1 | awk -F@ '{print $2}')" >> "${HIST}"
