#!/usr/bin/env bash
# =============================================================================
# backup-lib.sh —— magpie-gw 备份仓公共函数库（2026-12-12 批示：公共化）
# 消费方：tools/fetch-config.sh、tools/make-backup.sh、deploy-kit/installer/install.sh
# 用法：source "$(dirname "${BASH_SOURCE[0]}")/../common/backup-lib.sh"
# 约定：api.github.com；token 四级（GH_TOKEN > GITHUB_TOKEN > deploy/gw-deploy.env > token 文件）
# =============================================================================
# 需调用方先设置：BK_TOKEN_FILE（默认 $HOME/.config/magpie-gw/backup.token）
BK_TOKEN_FILE="${BK_TOKEN_FILE:-$HOME/.config/magpie-gw/backup.token}"
# 自动加载同目录 config-lib（cfg_get 供 yaml token 源；加载失败由 type 守卫回落）
_CL="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config-lib.sh"
[ -f "$_CL" ] && source "$_CL"

bk_token_resolve() {   # 输出 token；找不到输出空
  if [ -n "${GH_TOKEN:-}" ]; then printf '%s' "$GH_TOKEN"
  elif [ -n "${GITHUB_TOKEN:-}" ]; then printf '%s' "$GITHUB_TOKEN"
  elif type cfg_get >/dev/null 2>&1 && [ -n "$(cfg_get deploy.gh_token 2>/dev/null || true)" ]; then
    printf '%s' "$(cfg_get deploy.gh_token)"          # v20-P4②：yaml-only 唯一来源（config.yaml deploy.gh_token）
  elif [ -f deploy/gw-deploy.env ]; then grep -E '^GH_TOKEN=' deploy/gw-deploy.env 2>/dev/null | head -1 | cut -d= -f2-
  elif [ -f "$BK_TOKEN_FILE" ]; then cat "$BK_TOKEN_FILE"
  else printf ''; fi
}

bk_api() {             # bk_api GET|PATCH|POST <api-path> [json-body]；输出响应体
  local method="$1" path="$2" body="${3:-}"
  local tok; tok="$(bk_token_resolve)"
  [ -n "$tok" ] || { echo "[bk] 缺少备份仓 token（GH_TOKEN / deploy/gw-deploy.env / $BK_TOKEN_FILE）" >&2; return 1; }
  if [ -n "$body" ]; then
    curl -fsSL -X "$method" -H "Authorization: Bearer ${tok}" -H "Content-Type: application/json" -d "$body" "https://api.github.com${path}"
  else
    curl -fsSL -X "$method" -H "Authorization: Bearer ${tok}" "https://api.github.com${path}"
  fi
}

bk_list_dir() {        # bk_list_dir <repo> <branch> <dir-in-repo>；输出 contents JSON
  local repo="$1" branch="$2" dir="$3"
  bk_api GET "/repos/${repo}/contents/${dir}?ref=${branch}"
}

bk_pick_latest() {     # bk_pick_latest <json> <prefix> <suffix>；按文件名排序取最大；输出文件名
  local json="$1" prefix="$2" suffix="$3"
  printf '%s' "$json" | grep -o '"name": *"[^"]*"' | sed 's/"name": *"//; s/"$//' \
    | grep "^${prefix}" | grep "${suffix}$" | sort | tail -1
}

bk_download_file() {   # bk_download_file <repo> <branch> <path-in-repo> <outfile>
  # v21-M6 重写：git 链路（213 出站代理对 api.github.com 写路径 404，读 git 免凭证可用）
  local repo="$1" branch="$2" path="$3" out="$4" _work
  _work="$(mktemp -d)"
  # 容器内直连 github.com 读私有仓必须带凭证；宿主代理场景免凭证亦可
  local _c="https://github.com/${repo}.git"
  [ -n "${GIT_PUSH_CRED:-}" ] && _c="https://${GIT_PUSH_CRED}@github.com/${repo}.git"
  if git clone -q --depth 1 --branch "$branch" "$_c" "$_work/r" 2>/dev/null \
     && [ -f "$_work/r/${path}" ]; then
    cp "$_work/r/${path}" "$out"; rm -rf "$_work"; return 0
  fi
  rm -rf "$_work"
  echo "[bk] git 拉取失败：${repo}@${branch}:${path}" >&2; return 2
}

bk_push_file() {       # bk_push_file <repo> <branch> <path-in-repo> <localfile> <message>
  # v21-M6 重写：git clone→commit→push（写凭证 GIT_PUSH_CRED=user:token env）；
  # 凭证缺失或推送失败 → 落本地快照 /var/lib/devbox/backup-snapshot/ 并返回 local-snapshot（不阻塞部署）
  local repo="$1" branch="$2" path="$3" localfile="$4" msg="$5"
  local _snap _work
  _snap="/var/lib/devbox/backup-snapshot/$(printf '%s' "${repo}/${path}" | tr '/' '_')"
  mkdir -p "$(dirname "$_snap")"; cp "$localfile" "$_snap"
  if [ -z "${GIT_PUSH_CRED:-}" ]; then
    echo "[bk] 无推送凭证（GIT_PUSH_CRED=user:token），配置已落本地快照：${_snap}" >&2
    printf 'local-snapshot'; return 0
  fi
  _work="$(mktemp -d)"
  local _c="https://github.com/${repo}.git"
  [ -n "${GIT_PUSH_CRED:-}" ] && _c="https://${GIT_PUSH_CRED}@github.com/${repo}.git"
  if ! git clone -q --depth 1 --branch "$branch" "$_c" "$_work/r" 2>/dev/null; then
    git init -q "$_work/r" && git -C "$_work/r" checkout -q -b "$branch"
  fi
  mkdir -p "$_work/r/$(dirname "$path")"; cp "$localfile" "$_work/r/${path}"
  if ( cd "$_work/r" \
       && git add -A -- "$path" \
       && ( git diff --cached --quiet || git -c user.name=devbox-v21 -c user.email=devbox-v21@local commit -qm "$msg" ) \
       && git push -q "https://${GIT_PUSH_CRED}@github.com/${repo}.git" "HEAD:refs/heads/${branch}" ); then
    local _cid; _cid="$(git -C "$_work/r" rev-parse HEAD 2>/dev/null || printf 'git-pushed')"
    rm -rf "$_work"; printf '%s' "$_cid"
    return 0
  fi
  rm -rf "$_work"
  echo "[bk] git 推送失败（已留本地快照 ${_snap}）" >&2; printf 'local-snapshot'; return 0
}

bk_host_short() {      # 主机短名：HOST_SHORT_NAME env > 宿主网络栈 hostname（--uts host）> 本机 hostname -s
  if [ -n "${HOST_SHORT_NAME:-}" ]; then printf '%s' "$HOST_SHORT_NAME"; return; fi
  local h
  h="$(docker run --rm --uts host --entrypoint sh "${BK_KIT_IMAGE:-ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest}" hostname -s 2>/dev/null || true)"
  [ -n "$h" ] || h="$(hostname -s 2>/dev/null || true)"
  printf '%s' "$h"
}
