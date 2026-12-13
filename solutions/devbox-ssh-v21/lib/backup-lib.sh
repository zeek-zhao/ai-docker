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
  local repo="$1" branch="$2" path="$3" out="$4"
  bk_api GET "/repos/${repo}/contents/${path}?ref=${branch}" \
    | python3 -c 'import json,sys,base64; d=json.load(sys.stdin); sys.stdout.write(base64.b64decode(d["content"]).decode("utf-8"))' > "${out}.tmp"
  mv "${out}.tmp" "$out"
}

bk_push_file() {       # bk_push_file <repo> <branch> <path-in-repo> <localfile> <message>
  # blob → tree → commit → ref（原子、不动其他文件）；输出提交 sha
  local repo="$1" branch="$2" path="$3" localfile="$4" msg="$5"
  local branch_sha b64 blob tree commit
  branch_sha="$(bk_api GET "/repos/${repo}/branches/${branch}" | python3 -c "import json,sys;print(json.load(sys.stdin)['commit']['sha'])")"
  b64="$(base64 -w0 "$localfile")"
  blob="$(bk_api POST "/repos/${repo}/git/blobs" "{\"content\":\"${b64}\",\"encoding\":\"base64\"}" | python3 -c "import json,sys;print(json.load(sys.stdin)['sha'])")"
  tree="$(bk_api POST "/repos/${repo}/git/trees" "{\"base_tree\":\"${branch_sha}\",\"tree\":[{\"path\":\"${path}\",\"mode\":\"100644\",\"type\":\"blob\",\"sha\":\"${blob}\"}]}" | python3 -c "import json,sys;print(json.load(sys.stdin)['sha'])")"
  commit="$(bk_api POST "/repos/${repo}/git/commits" "{\"message\":\"${msg}\",\"tree\":\"${tree}\",\"parents\":[\"${branch_sha}\"]}" | python3 -c "import json,sys;print(json.load(sys.stdin)['sha'])")"
  bk_api PATCH "/repos/${repo}/git/refs/heads/${branch}" "{\"sha\":\"${commit}\"}" >/dev/null
  printf '%s' "$commit"
}

bk_host_short() {      # 主机短名：HOST_SHORT_NAME env > 宿主网络栈 hostname（--uts host）> 本机 hostname -s
  if [ -n "${HOST_SHORT_NAME:-}" ]; then printf '%s' "$HOST_SHORT_NAME"; return; fi
  local h
  h="$(docker run --rm --uts host --entrypoint sh "${BK_KIT_IMAGE:-ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest}" hostname -s 2>/dev/null || true)"
  [ -n "$h" ] || h="$(hostname -s 2>/dev/null || true)"
  printf '%s' "$h"
}
