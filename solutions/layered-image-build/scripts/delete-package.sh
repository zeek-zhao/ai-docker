#!/usr/bin/env bash
# =============================================================================
# delete-package.sh —— GHCR 整包删除（legacy 清理；E5·F4）
# 版本：v1.0 · 2026-12-12 · 维护人：zeek.zhao
# 用法: delete-package.sh <包名> [包名...]    环境变量：GH_TOKEN（必须 user PAT，
#       且需 delete_packages 权限——仓库 GITHUB_TOKEN 无 user 包 REST 权限，
#       口径同 gc-tags.sh 头注释）APPLY=1 实删（默认 dry-run）
# 说明: 用于删除历史命名遗留包（如 dvbox-ssh / dvbox-sshd / dvbox-ts）。
#       404 视为已删除/不存在，跳过不报错。
# =============================================================================
set -euo pipefail

TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-${REGISTRY_PAT:-}}}"
[ -n "$TOKEN" ] || { echo "[delpkg][FATAL] 需要 GH_TOKEN（user PAT，delete_packages 权限）" >&2; exit 1; }
APPLY="${APPLY:-0}"
OWNER="${OWNER:-${GITHUB_REPOSITORY_OWNER:-}}"
API="https://api.github.com"

# 无 OWNER 时回退：从 user PAT 反查登录名（/user）
if [ -z "$OWNER" ]; then
  OWNER="$(curl -fsSL -H "Authorization: Bearer $TOKEN" "${API}/user" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("login",""))')"
  [ -n "$OWNER" ] || { echo "[delpkg][FATAL] 无法解析 OWNER" >&2; exit 1; }
fi

for pkg in "$@"; do
  code="$(curl -sS -o /tmp/delpkg-"$pkg".json -w '%{http_code}' \
    -H "Authorization: Bearer $TOKEN" \
    "${API}/users/${OWNER}/packages/container/${pkg}")"
  if [ "$code" = "404" ]; then
    echo "[delpkg] ${pkg}: 不存在（已清理），跳过"
    continue
  fi
  if [ "$code" != "200" ]; then
    echo "[delpkg] ${pkg}: 读取失败 http=$code" >&2
    continue
  fi
  pid="$(python3 -c 'import json;print(json.load(open("/tmp/delpkg-'"$pkg"'.json")).get("id",""))')"
  vis="$(python3 -c 'import json;v=json.load(open("/tmp/delpkg-'"$pkg"'.json")).get("visibility","");print(v)')"
  echo "[delpkg] ${pkg}: id=${pid} visibility=${vis} ${APPLY:+(APPLY 模式将删除)}"
  if [ "$APPLY" = "1" ]; then
    dcode="$(curl -sS -o /dev/null -w '%{http_code}' -X DELETE \
      -H "Authorization: Bearer $TOKEN" \
      "${API}/users/${OWNER}/packages/container/${pkg}")"
    case "$dcode" in
      204) echo "[delpkg] ${pkg}: 已删除" ;;
      403) echo "[delpkg] ${pkg}: 403 —— token 缺 delete_packages 权限或包归属不匹配" >&2; exit 1 ;;
      *)   echo "[delpkg] ${pkg}: 删除失败 http=$dcode" >&2; exit 1 ;;
    esac
  fi
done
echo "[delpkg] 完成（APPLY=${APPLY}）"
