#!/usr/bin/env bash
# =============================================================================
# mcp-suite 部署/升级入口（镜像替换式升级；数据与身份持久化口径见 README §升级）
# 用法：deploy-up.sh [镜像引用]        # 缺省 = 备份仓 YAML meta.image 或 mcp-suite:final 别名
# 前置：.mcp-suite.local（本地文件，不入库）提供：
#   BACKUP_REPO=zeek-zhao/backup   GH_TOKEN_FILE=<token 文件路径>
#   CONFIG_REMOTE_PATH=mcp/mcp-suite.yaml      LOCAL_CONFIG=<本地 YAML 路径，可选（优先用本地）>
# 流程：取 YAML（本地优先，否则 gh api 备份仓）→ 读 meta.listen/image → 镜像替换式 up -d
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_FILE="${HERE}/.mcp-suite.local"
[ -f "${LOCAL_FILE}" ] || { echo "[deploy] 缺 ${LOCAL_FILE}（见脚本头注释）" >&2; exit 2; }
# shellcheck source=/dev/null
source "${LOCAL_FILE}"

YAML_PATH="${LOCAL_CONFIG:-}"
if [ -z "${YAML_PATH}" ] || [ ! -f "${YAML_PATH}" ]; then
  TMP_YAML="$(mktemp /tmp/mcp-suite.XXXXXX.yaml)"; trap 'rm -f "${TMP_YAML}"' EXIT
  : "${BACKUP_REPO:?BACKUP_REPO 未配置}" "${GH_TOKEN_FILE:?GH_TOKEN_FILE 未配置}"
  : "${CONFIG_REMOTE_PATH:=mcp/mcp-suite.yaml}"
  GH_TOKEN="$(cat "${GH_TOKEN_FILE}")" \
  gh api "repos/${BACKUP_REPO}/contents/${CONFIG_REMOTE_PATH}" --jq '.content' | base64 -d > "${TMP_YAML}"
  YAML_PATH="${TMP_YAML}"
  echo "[deploy] 已从备份仓取回 YAML：${BACKUP_REPO}/${CONFIG_REMOTE_PATH}"
fi

LISTEN="$(python3 -c "import sys,yaml;print(yaml.safe_load(open(sys.argv[1])).get('meta',{}).get('listen',8888))" "${YAML_PATH}")"
IMAGE="${1:-$(python3 -c "import sys,yaml;d=yaml.safe_load(open(sys.argv[1]));print(d.get('meta',{}).get('image','ghcr.io/zeek-zhao/mcp-suite:final'))" "${YAML_PATH}")}"
echo "[deploy] listen=${LISTEN} image=${IMAGE}"

cd "${HERE}"
docker compose --env-file <(printf 'MCP_SUITE_IMAGE=%s\nMCP_SUITE_LISTEN=%s\nMCP_SUITE_CONFIG_FILE=%s\n' \
  "${IMAGE}" "${LISTEN}" "${YAML_PATH}") up -d --force-recreate
docker ps --filter name=^mcp-suite$ --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
