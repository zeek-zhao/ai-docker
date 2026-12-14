#!/usr/bin/env bash
# =============================================================================
# gc-tags.sh —— GHCR 包版本滚动回收（v0.4 §4.2 tag GC；IMG-LAYER-002 统一实现）
# 用法: GH_TOKEN=<user PAT> GC_PKG=magpie-gw KEEP=3 bash gc-tags.sh
#       可选 GC_PROTECT_REGEX：受保护 tag 正则（命中任一即整版本保留）。
#       默认覆盖全部方案族 rolling 别名（gw/ts/dsh/ssh/base/toolchain/core/kit/
#       magpie/caddy/tailscale）与版本锚点（gw-v<VER>）。
# 权限口径（2026-12-11 实锤）：仓库 GITHUB_TOKEN 只有 docker 推拉权限，
#   不能访问 user 命名空间包的 REST API（列表 403/404）——GC 必须使用
#   user PAT（仓库 secrets.REGISTRY_PAT）。
# 策略（多 tag 共享同一 manifest/版本，故按「版本」回收）：
#   · 保护：命中 GC_PROTECT_REGEX 的版本一律保留
#   · 回收：其余版本按 created_at 降序保留最近 KEEP 个，其余 DELETE
# 实现：候选筛选用 python3（jq 1.6 对 `(x // [])[]` 存在误求值 bug，2026-12-11
#   实锤：候选数错报 3/21，致 GC 静默漏删——见 issues/v20/E2-阶段A.md）。
# 无 delete 权限时告警跳过（PR 场景正常：push 仅在 main 分支执行 GC）。
# =============================================================================
set -euo pipefail
PKG="${GC_PKG:?need GC_PKG}"
KEEP="${KEEP:-3}"
PROTECT="${GC_PROTECT_REGEX:-^(gw|ts|dsh|ssh|base|toolchain|core|kit|magpie|caddy|tailscale)$|^gw-v[0-9]}"
API="https://api.github.com"
AUTH="Authorization: Bearer ${GH_TOKEN:?need GH_TOKEN}"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

PAGE=1
while :; do
  if ! curl -sf -H "${AUTH}" "${API}/user/packages/container/${PKG}/versions?per_page=100&page=${PAGE}" -o "${TMP}/p${PAGE}.json"; then
    echo "[gc][WARN] 版本列表不可读（权限不足或包不存在）：${PKG}"
    exit 0
  fi
  N="$(python3 -c "import json,sys; print(len(json.load(open('${TMP}/p${PAGE}.json'))))")"
  [ "${N}" -gt 0 ] || break
  PAGE=$((PAGE + 1))
  [ "${PAGE}" -gt 5 ] && break
done

python3 - "${TMP}" "${PROTECT}" "${KEEP}" << 'PYEOF' > "${TMP}/del.txt"
import glob, json, os, re, sys
tmp, prot, keep = sys.argv[1], sys.argv[2], int(sys.argv[3])
pat = re.compile(prot)
versions = []
for f in sorted(glob.glob(os.path.join(tmp, "p*.json"))):
    versions += json.load(open(f))
def tags(v):
    try:
        return v["metadata"]["container"].get("tags") or []
    except (KeyError, TypeError, AttributeError):
        return []
cands = sorted(
    ((v["created_at"], v["id"]) for v in versions if not any(pat.match(t) for t in tags(v))),
    key=lambda x: x[0], reverse=True)
print(f"[gc] {os.environ.get('GC_PKG','')}: 候选 {len(cands)}，保留最近 {keep}", file=sys.stderr)
for _, vid in cands[keep:]:
    print(vid)
PYEOF

TOTAL="$(grep -c . "${TMP}/del.txt" || true)"
if [ "${TOTAL}" -eq 0 ]; then
  echo "[gc] ${PKG}: 无需回收"
  exit 0
fi
while read -r ID; do
  [ -n "${ID}" ] || continue
  if curl -sf -X DELETE -H "${AUTH}" "${API}/user/packages/container/${PKG}/versions/${ID}" >/dev/null; then
    echo "[gc] ${PKG}: 已删除 version ${ID}"
  else
    echo "[gc][WARN] ${PKG}: version ${ID} 删除失败（无 delete-packages 权限？）跳过"
  fi
done < "${TMP}/del.txt"
echo "[gc] ${PKG}: 完成（候选 ${TOTAL}，保留最近 ${KEEP}）"
