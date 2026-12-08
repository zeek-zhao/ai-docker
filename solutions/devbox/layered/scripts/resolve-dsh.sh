#!/usr/bin/env bash
# resolve-dsh.sh —— IMG-LAYER-001 版本/插件探测（README §7.2）
# 产物: state/resolved.json {"dsh_version","plugin_hash","generated_at"}
# STRICT=1（默认）时关键插件无兼容版本 → 中止。FORCE 见 README §6。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_REPO="${SRC_REPO:-/home/jenkins/zeek_work/ai-docker}"
REGISTRY="${NPM_REGISTRY:-https://registry.npmmirror.com}"
DSH_RANGE="${DSH_RANGE:-latest}"
STRICT="${STRICT:-1}"
GEN="${SRC_REPO}/solutions/devbox/tools/build/gen-dsh-plugin-list.sh"
SNAP="${ROOT}/config/plugin-sources.snapshot.yaml"
OUT="${ROOT}/state/resolved.json"
GEN_OUT="${ROOT}/out/dshgen"

# 1) 快照插件源（只读复制，用于哈希）
cp "${SRC_REPO}/solutions/devbox/config/dsh/plugin-sources.yaml" "${SNAP}"

# 2) npm view 解析版本（重试 3 次）
resolved=""
for i in 1 2 3; do
  resolved="$(npm view --registry "${REGISTRY}" "@deepseek-ai/dsh@${DSH_RANGE}" version 2>/dev/null | tail -1 | tr -d '"')" && [ -n "${resolved}" ] && break
  echo "[resolve] npm view 第 ${i} 次失败，重试…"; sleep $((i*5))
done
[ -n "${resolved}" ] || { echo "[resolve][FATAL] npm view 3 次均失败，中止（不构建、不动别名）"; exit 1; }
echo "[resolve] dsh resolved=${resolved}"

# 3) 生成插件清单（复用仓库脚本，不改它）
rm -rf "${GEN_OUT}"; mkdir -p "${GEN_OUT}"
chmod +x "${GEN}"
"${GEN}" --dsh-version "${resolved}" --sources "${SNAP}" --out "${GEN_OUT}"
[ -f "${GEN_OUT}/package.json" ] || { echo "[resolve][FATAL] 清单生成失败（无 package.json）"; exit 1; }

# 4) STRICT 校验：生成器输出含 "NO_MATCH"（关键插件无兼容版本）即中止
if grep -qi "NO_MATCH" "${GEN_OUT}"/*.json "${GEN_OUT}"/*.txt 2>/dev/null; then
  if [ "${STRICT}" = "1" ]; then
    echo "[resolve][FATAL] STRICT=1：存在关键插件无兼容版本，中止"; exit 1
  fi
  echo "[resolve][WARN] STRICT=0：存在无兼容版本插件，继续"
fi

# 5) 插件哈希 = package.json 内容 + plugin-sources 快照中 URL 字符串（README §10.9）
plugin_hash="$( { cat "${GEN_OUT}/package.json"; grep -oE 'https?://[^"'"'"' ]+' "${SNAP}" | sort -u; } | sha256sum | awk '{print $1}' )"

# 6) 写 resolved.json
mkdir -p "${ROOT}/state"
ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
cat > "${OUT}" <<EOF
{"dsh_version":"${resolved}","plugin_hash":"${plugin_hash}","generated_at":"${ts}"}
EOF
cat "${OUT}"
echo "[resolve] OK"
