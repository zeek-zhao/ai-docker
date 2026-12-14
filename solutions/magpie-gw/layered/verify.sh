#!/usr/bin/env bash
# =============================================================================
# verify.sh —— magpie-gw 逐层验证探针（IMG-02；引擎 build/verify 阶段委托）
# 签名（引擎约定）：verify.sh <层名> <内容标签>
# 仅在真实构建后运行（需要本地镜像）；离线结构校验走 tests/layered-schema.bats
# =============================================================================
set -euo pipefail
LAYER="${1:?usage: verify.sh <layer> <content-tag>}"
TAG="${2:?usage: verify.sh <layer> <content-tag>}"
T="$(mktemp -d /tmp/magpie-verify.XXXXXX)"
trap 'rm -rf "${T}"' EXIT

case "${LAYER}" in
  plugins)
    # scratch 产物层：create+cp 验包（无需 shell）
    cid="$(docker create "${TAG}")"
    docker cp "${cid}:/opt/mcp/plugins/package.json" "${T}/package.json" >/dev/null
    docker rm -f "${cid}" >/dev/null
    jq -e '.dependencies | length > 0' "${T}/package.json" >/dev/null
    ;;
  final)
    docker run --rm --entrypoint sh "${TAG}" -c \
      'test -x /usr/local/bin/docker-entrypoint.sh && test -s /opt/magpie-seed/plugins/package.json && test -d /opt/magpie-baked && test -d /data'
    ;;
  *) echo "[verify][FATAL] 未知层: ${LAYER}" >&2; exit 2 ;;
esac
echo "[verify][${LAYER}] PASS"
