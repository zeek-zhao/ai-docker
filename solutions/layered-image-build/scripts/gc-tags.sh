#!/usr/bin/env bash
# =============================================================================
# gc-tags.sh —— GHCR 包版本滚动回收（v0.4 §4.2 tag GC；IMG-LAYER-002 统一实现）
# 用法: GH_TOKEN=… GC_PKG=magpie-gw KEEP=3 bash gc-tags.sh
# 策略（多 tag 共享同一 manifest/版本，故按「版本」回收）：
#   · 保护：携带版本锚点 tag（gw-v<VER>）或 rolling 别名（gw）的版本一律保留
#   · 回收：其余版本按 created_at 降序保留最近 KEEP 个，其余 DELETE
#   · 版本内容寻址 tag（gw-<hash>）随其版本一起保留/回收
# 无 delete 权限时告警跳过（PR 场景正常：push-gw 仅在 main 分支执行 GC）。
# =============================================================================
set -euo pipefail
PKG="${GC_PKG:?need GC_PKG}"
KEEP="${KEEP:-3}"
API="https://api.github.com"
AUTH="Authorization: Bearer ${GH_TOKEN:?need GH_TOKEN}"
TMP="$(mktemp)"
trap 'rm -f "${TMP}" "${TMP}.cand" "${TMP}.del"' EXIT
PAGE=1
while :; do
  if ! RESP="$(curl -sf -H "${AUTH}" "${API}/user/packages/container/${PKG}/versions?per_page=100&page=${PAGE}")"; then
    echo "[gc][WARN] 版本列表不可读（权限不足或包不存在）：${PKG}"
    exit 0
  fi
  N="$(printf '%s' "${RESP}" | jq length)"
  [ "${N}" -gt 0 ] || break
  printf '%s\n' "${RESP}" | jq -c '.[]' >> "${TMP}"
  PAGE=$((PAGE + 1))
  [ "${PAGE}" -gt 5 ] && break
done
[ -s "${TMP}" ] || { echo "[gc] ${PKG}: 无版本记录"; exit 0; }
# 候选 = 未携带保护 tag（gw-v<VER> 版本锚点 / gw rolling / latest）的版本
jq -r 'select(
  ([(.metadata.container.tags // [])[] | test("^gw-v[0-9]")] | length) == 0
  and ([(.metadata.container.tags // [])[] | select(. == "gw" or . == "latest")] | length) == 0
) | [.id, .created_at] | @tsv' "${TMP}" | sort -k2,2r > "${TMP}.cand" || true
TOTAL="$(wc -l < "${TMP}.cand" | tr -d ' ')"
if [ "${TOTAL}" -le "${KEEP}" ]; then
  echo "[gc] ${PKG}: 候选 ${TOTAL} ≤ 保留 ${KEEP}，无需回收"
  exit 0
fi
tail -n +"$((KEEP + 1))" "${TMP}.cand" | cut -f1 > "${TMP}.del"
while read -r ID; do
  [ -n "${ID}" ] || continue
  if curl -sf -X DELETE -H "${AUTH}" "${API}/user/packages/container/${PKG}/versions/${ID}" >/dev/null; then
    echo "[gc] ${PKG}: 已删除 version ${ID}"
  else
    echo "[gc][WARN] ${PKG}: version ${ID} 删除失败（无 delete-packages 权限？）跳过"
  fi
done < "${TMP}.del"
echo "[gc] ${PKG}: 完成（候选 ${TOTAL}，保留最近 ${KEEP}）"
