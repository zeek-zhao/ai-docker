#!/usr/bin/env bash
# =============================================================================
# verify.sh —— mcp-gw 逐层验证探针（IMG-02；引擎 build/verify 阶段委托）
# 签名（引擎约定）：verify.sh <层名> <内容标签>
# 仅在真实构建后运行（需要本地镜像与网络）；离线结构校验走 tests/layered-schema.bats
# =============================================================================
set -euo pipefail
LAYER="${1:?usage: verify.sh <layer> <content-tag>}"
TAG="${2:?usage: verify.sh <layer> <content-tag>}"

case "${LAYER}" in
  base)
    docker run --rm --entrypoint sh "${TAG}" -c \
      'command -v tini >/dev/null && command -v caddy >/dev/null && command -v supervisord >/dev/null && id mcp | grep -q "uid=10001"'
    ;;
  runtime)
    docker run --rm --entrypoint sh "${TAG}" -c \
      'node --version | grep -q "^v22" && supergateway --help 2>&1 | head -1 | grep -qi supergateway'
    ;;
  gerrit)
    docker run --rm --entrypoint sh "${TAG}" -c \
      'test -f /opt/mcp/gerrit/launcher.py && /opt/mcp/gerrit/venv/bin/pip show gerrit-mcp-server >/dev/null && /opt/mcp/gerrit/venv/bin/pip show mcp >/dev/null'
    ;;
  atlassian)
    docker run --rm --entrypoint sh "${TAG}" -c \
      'test -f /opt/mcp/atlassian/launcher.py && /opt/mcp/atlassian/venv/bin/pip show mcp-atlassian >/dev/null'
    ;;
  github)
    docker run --rm --entrypoint sh "${TAG}" -c \
      'test -x /opt/mcp/github/bin/github-mcp-server && test -f /opt/mcp/github/launcher.mjs'
    ;;
  jenkins)
    docker run --rm --entrypoint sh "${TAG}" -c \
      'test -f /opt/mcp/jenkins/launcher.mjs && test -d /opt/mcp/jenkins/node_modules && node -e "require.resolve(\"jenkins-mcp-server\",{paths:[\"/opt/mcp/jenkins/node_modules\"]})" >/dev/null'
    ;;
  final)
    docker run --rm --entrypoint sh -u root "${TAG}" -c \
      'test -f /opt/mcp-gw/.built && test -x /usr/local/bin/verify \
       && python3 /opt/mcp-gw/tools/runtime/render-config.py /opt/mcp-gw/config/mcp-gw.example.yaml /tmp/rv \
       && test -f /tmp/rv/supervisor/conf.d/mcp.conf && test -f /tmp/rv/caddy/Caddyfile'
    ;;
  *) echo "[verify][FATAL] 未知层: ${LAYER}" >&2; exit 2 ;;
esac
echo "[verify][${LAYER}] PASS"
