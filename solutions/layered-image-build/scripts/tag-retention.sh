#!/usr/bin/env bash
# =============================================================================
# tag-retention.sh —— GHCR 内容标签保留策略（IMG-LAYER-002 §retention）
# 版本：v1.0 · 2026-12-10 · 维护人：zeek.zhao
# 用法: tag-retention.sh <方案ID>    环境变量：KEEP(默认3) APPLY=1 实删 GITHUB_TOKEN/GHCR_TOKEN
# 规则：①内容标签形如 <family>-<hash12>（family 小写字母开头，hash 12 位十六进制）；
#       ②滚动别名（不带 -hash 后缀）永不删除；③每个 family 仅保留最新 KEEP 个
#         （按 GHCR version created_at 降序），其余版本删除；④默认 dry-run。
# =============================================================================
set -euo pipefail
ENGINE_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${ENGINE_SCRIPTS}/lib.sh"

SOL="${1:?usage: tag-retention.sh <solution-id>}"
layered_init "${SOL}"
TOKEN="${GITHUB_TOKEN:-${GHCR_TOKEN:-}}"
[ -n "${TOKEN}" ] || { echo "[retention][FATAL] 需要 GITHUB_TOKEN（或 GHCR_TOKEN）" >&2; exit 1; }
API="https://api.github.com"
PKG_PATH="user/packages/container/${IMAGE}"
KEEP="${KEEP:-3}"
APPLY="${APPLY:-0}"

# 拉全量版本（分页）
versions=""; page=1
while :; do
  chunk="$(curl -fsSL -H "Authorization: Bearer ${TOKEN}" \
    "${API}/${PKG_PATH}/versions?per_page=100&page=${page}")"
  n="$(printf '%s' "${chunk}" | jq 'length')"
  [ "${n}" -eq 0 ] && break
  versions="${versions}${chunk}\n"
  [ "${n}" -lt 100 ] && break
  page=$((page + 1))
done

# 输出：<created_at>\t<version_id>\t<family>\t<tags逗号拼接>，仅含可删版本（全部 tag 均为内容标签）
DELETABLE="$(printf "${versions}" | jq -r '
  .[] | select(.tags | length > 0) |
  [.created_at, (.id|tostring), (.tags|join(","))] | @tsv' | awk -F'\t' '
  {
    ok=1; fam="";
    n=split($3, tags, ",");
    for (i=1; i<=n; i++) {
      if (tags[i] !~ /^[a-z][a-z0-9]*-[0-9a-f]{12}$/) { ok=0; break }
      if (fam=="") { fam=tags[i]; sub(/-[0-9a-f]{12}$/,"",fam) }
    }
    if (ok) print $1"\t"$2"\t"fam"\t"$3
  }')"

if [ -z "${DELETABLE}" ]; then echo "[retention] 无可删内容标签"; exit 0; fi
# 按 family 分组、时间降序、保留前 KEEP
PLAN="$(printf '%s\n' "${DELETABLE}" | sort -t$'\t' -k1,1r | awk -F'\t' -v keep="${KEEP}" '
  { seen[$3]++; if (seen[$3] > keep) print }')"

if [ -z "${PLAN}" ]; then
  echo "[retention] 各 family 均在保留额度内（KEEP=${KEEP}）"; exit 0
fi
echo "[retention] 计划删除（KEEP=${KEEP}，family 内最新优先）："
printf '%s\n' "${PLAN}" | awk -F'\t' '{printf "  %s  ver=%s  tags=%s\n", $1, $2, $4}'

if [ "${APPLY}" != "1" ]; then
  echo "[retention] dry-run（APPLY=1 实删）"; exit 0
fi
fail=0
while IFS=$'\t' read -r _ ver _ _; do
  if curl -fsSL -X DELETE -H "Authorization: Bearer ${TOKEN}" \
       "${API}/${PKG_PATH}/versions/${ver}" >/dev/null; then
    echo "[retention] 已删 version=${ver}"
  else
    echo "[retention][WARN] 删除失败 version=${ver}"; fail=1
  fi
done <<< "${PLAN}"
layered_log "retention" "OK deleted=$(printf '%s\n' "${PLAN}" | wc -l) keep=${KEEP}"
exit "${fail}"
