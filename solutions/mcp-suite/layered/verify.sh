#!/usr/bin/env bash
# mcp-suite 分层验证：layered/verify.sh <layer> <tag>（引擎在构建后调用）
set -euo pipefail
LAYER="${1:?layer}"; TAG="${2:?tag}"
case "${LAYER}" in
  base)
    docker run --rm "${TAG}" bash -c 'grep -q "24.04" /etc/os-release && id mcp >/dev/null && command -v tini jq curl >/dev/null' ;;
  runtime)
    docker run --rm "${TAG}" bash -c 'python3 --version | grep -q "Python 3.12" && node --version | grep -q "^v22" && test -x /usr/local/bin/supergateway && test -f /etc/pip.conf' ;;
  gerrit)
    docker run --rm "${TAG}" bash -c 'test -f /opt/mcp/gerrit/launcher.py && /opt/mcp/gerrit/venv/bin/pip show gerrit-mcp-server | grep -q "^Version: 1.0.8" && /opt/mcp/gerrit/venv/bin/pip show mcp | grep -q "^Version: 1.30.0"' ;;
  atlassian)
    docker run --rm "${TAG}" bash -c 'test -f /opt/mcp/atlassian/launcher.py && /opt/mcp/atlassian/venv/bin/pip show mcp-atlassian | grep -q "^Version: 0.23.1"' ;;
  github)
    docker run --rm "${TAG}" bash -c 'test -f /opt/mcp/github/launcher.mjs && test -x /opt/mcp/github/bin/github-mcp-server && /opt/mcp/github/bin/github-mcp-server --version | grep -q "2\.1\.0"' ;;
  jenkins)
    docker run --rm "${TAG}" bash -c 'test -f /opt/mcp/jenkins/launcher.mjs && cd /opt/mcp/jenkins && node -e "require.resolve(\"jenkins-mcp-server/package.json\")" ' ;;
  final)
    docker run --rm -u root --entrypoint bash "${TAG}" -c '
      test -f /opt/mcp-suite/.built &&
      test -x /opt/mcp-suite/tools/render-config.py &&
      command -v caddy >/dev/null &&
      caddy version >/dev/null &&
      python3 /opt/mcp-suite/tools/render-config.py /opt/mcp-suite/config/mcp-suite.example.yaml /tmp/rv &&
      test -f /tmp/rv/supervisor/conf.d/mcp.conf &&
      grep -q "program:mcp-jenkins-site-a" /tmp/rv/supervisor/conf.d/mcp.conf &&
      grep -q "handle /mcp/jenkins-site-a" /tmp/rv/caddy/Caddyfile &&
      grep -q ":8888" /tmp/rv/caddy/Caddyfile' ;;
  *) echo "[verify][mcp-suite] 未知层: ${LAYER}" >&2; exit 1 ;;
esac
echo "[verify][mcp-suite][${LAYER}] PASS"
