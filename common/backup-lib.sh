#!/usr/bin/env bash
# =============================================================================
# backup-lib.sh —— 备份仓/快照公共函数库（W0-5 / BK-04 上游化定版，2026-12-15）
#
# 定版说明（授权域二选一）：
#   定版为单文件 common/backup-lib.sh（本文件位），不迁 common/backup/ 目录——
#   docs/13.1 §7 已登记 common 正源消费 2 处（magpie-gw fetch-config/make-backup）
#   ＋ 套件镜像 Dockerfile.suite COPY common/ 公共库（v27 T-S1 起 deploy-suite:kit），
#   路径不变零破坏；§5.2 的 common/backup/
#   {fetch,push} 封装属 BK-1/BK-3（Wave-1）范围，W0-5 只上游化 lib 本体。
#
# 来源登记（docs/13.1 附录 A 分叉差异逐项收编；W0-5 执行后附录 A 转历史档）：
#   [附录 A.1/A.2 · v21-M6 git 链路] git 模式 bk_download_file/bk_push_file 走
#     clone→commit→push（素材 solutions/devbox-ssh/lib/backup-lib.sh:46-89，
#     原消费方 tools/v21/config-push、tools/v21/config-fetch）。动因：213 出站
#     代理对 api.github.com 写路径 404，git 读路径免凭证可用；读私有仓仍须
#     GIT_PUSH_CRED（user:token env，docs/19 行 160 登记项）。
#   [附录 A.3 · 失败语义] local-snapshot：git 模式推送凭证缺失/推送失败不阻塞——
#     先落本地快照 BK_LOCAL_SNAPSHOT_DIR（默认 /var/lib/devbox/backup-snapshot），
#     输出字符串 local-snapshot 且 return 0。api 模式契约不变：恒输出 commit sha，
#     缺 token return 1（docs/13.1 §6.3.1 红线：api 契约返回值恒为 commit sha）。
#   [附录 A.3 · 提交身份] 固定提交身份：git 模式 commit 以 BK_GIT_USER/BK_GIT_EMAIL
#     （默认 devbox-v21 / devbox-v21@local）固定，与 token 属主无关。
#   [BK-03 口径] 纯目录快照：BK_SNAPSHOT_DIR/<子域>/<主机名>/<时间戳>/ 三级隔离
#     （同子域多机部署防互覆，主机名走 bk_host_name，HOSTNAME env 可覆写可溯源）；
#     保留份数 BK_KEEP（默认 5，分子域+主机名滚动删除）；sha256sums.txt 全量校验；
#     恢复前强制钩子位 bk_pre_restore_hook（目标现存文件必先快照，恢复可逆，
#     无跳过开关）。
#   [顺带加固] api 通道失败语义显式化：原实现 API 失败会落空文件/空 sha 继续走
#     后续步；现 bk_download_file API 失败 return 2、bk_push_file 逐步校验失败
#     return 2（成功路径行为不变）。方案侧分叉副本（solutions/devbox-ssh/lib、
#     mcp-gw/tools/lib）待 Wave-1 删除并改指本库。
#
# 模式开关（--git 模式）：
#   BK_MODE=api（默认，REST 契约与 2026-12-13 版一致）| git（v21-M6 git 通道）
#         | dir（纯目录快照，不触远端）
#   bk_set_mode --api|--git|--dir 切换；非法值拒绝 return 1；加载时 BK_MODE env
#   非法值回落 api 并告警。bk_push_file/bk_download_file 按模式分发；dir 模式
#   二者 return 64 并提示改用 bk_snapshot_push / bk_snapshot_latest。
#
# 函数清单（bk_* 前缀）：
#   契约不变（docs/13.1 §6.1 七函数）：
#     bk_token（token 四级解析）/ bk_api / bk_list_dir / bk_pick_latest /
#     bk_download_file / bk_push_file / bk_host_short
#   W0-5 新增：
#     bk_set_mode / bk_mode            模式开关与查询
#     bk_host_name                     快照隔离主机名（HOSTNAME > bk_host_short）
#     bk_git_url / bk_git_pick_latest  git 通道 URL 组装 / 最新快照名（空凭据拒绝）
#     bk_keep / bk_snapshot_prune      保留份数（默认 5）/ 滚动删除
#     bk_snapshot_push / bk_snapshot_list / bk_snapshot_latest
#                                      目录快照推送（sha256sums.txt）/ 列表 / 最新
#     bk_verify_sha256                 快照全量 sha256 校验（失败 return 3）
#     bk_pre_restore_hook              恢复前强制钩子位（可覆写实现，不可跳过调用）
#     bk_snapshot_restore              恢复（校验→钩子→原子落位→回读比对）
#
# 返回码约定：1 用法/缺参/文件缺失/拒绝；2 git/API 通道失败；3 sha256 校验失败；
#            64 该模式不支持的操作。0 成功。
# 依赖：bash、coreutils（date/mktemp/cp/sha256sum）、git（git 模式）、curl+python3
#       （api 模式）、grep/sed/sort；bk_host_short 另需 docker（仅在无
#       HOST_SHORT_NAME/HOSTNAME env 时触发）。
# 测试：common/tests/backup-lib.bats（仓根 `bash common/tests/run-tests.sh`，离线）。
# =============================================================================

# 需调用方先设置：BK_TOKEN_FILE（默认 $HOME/.config/magpie-gw/backup.token）
BK_TOKEN_FILE="${BK_TOKEN_FILE:-$HOME/.config/magpie-gw/backup.token}"
# 自动加载同目录 config-lib（cfg_get 供 yaml token 源；加载失败由 type 守卫回落）
_CL="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config-lib.sh"
[ -f "$_CL" ] && source "$_CL"
# 模式初值：BK_MODE env 可预置；非法值回落 api 并告警
case "${BK_MODE:-api}" in
  api|git|dir) ;;
  *) printf '[bk] BK_MODE 非法值：%s，回落 api\n' "${BK_MODE}" >&2; BK_MODE=api ;;
esac

bk_token() {   # 输出 token；找不到输出空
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
  local tok; tok="$(bk_token)"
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

# ---- 模式开关 --------------------------------------------------------------

bk_set_mode() {        # bk_set_mode --api|--git|--dir；非法值 return 1
  case "${1:-}" in
    --api) BK_MODE=api ;;
    --git) BK_MODE=git ;;
    --dir) BK_MODE=dir ;;
    *) printf '[bk] 用法: bk_set_mode --api|--git|--dir\n' >&2; return 1 ;;
  esac
}

bk_mode() {            # 输出当前模式（默认 api）
  printf '%s\n' "${BK_MODE:-api}"
}

# ---- 主机名 ----------------------------------------------------------------

bk_host_short() {      # 主机短名：HOST_SHORT_NAME env > 宿主网络栈 hostname（--uts host）> 本机 hostname -s
  if [ -n "${HOST_SHORT_NAME:-}" ]; then printf '%s' "$HOST_SHORT_NAME"; return; fi
  local h
  h="$(docker run --rm --uts host --network none "${BK_KIT_IMAGE:-ghcr.io/zeek-zhao/deploy-suite:kit}" hostname -s 2>/dev/null || true)"
  [ -n "$h" ] || h="$(hostname -s 2>/dev/null || true)"
  printf '%s' "$h"
}

bk_host_name() {       # 快照隔离主机名：HOSTNAME env（与 common/render-lib.sh 覆写口径一致）> bk_host_short；兜底 unknown-host
  if [ -n "${HOSTNAME:-}" ]; then printf '%s' "$HOSTNAME"; return; fi
  local h
  h="$(bk_host_short 2>/dev/null || true)"
  [ -n "$h" ] || h="unknown-host"
  printf '%s' "$h"
}

# ---- git 通道（v21-M6 收编）------------------------------------------------

bk_git_url() {         # bk_git_url <repo>；输出 git 通道 URL。GIT_PUSH_CRED 在位时拼入
  local repo="$1"      # 注意：输出含凭证，仅供库内使用，禁止回显/落日志
  [ -n "$repo" ] || return 1
  if [ -n "${GIT_PUSH_CRED:-}" ]; then printf 'https://%s@github.com/%s.git\n' "${GIT_PUSH_CRED}" "${repo}"
  else printf 'https://github.com/%s.git\n' "${repo}"; fi
}

bk_git_pick_latest() { # bk_git_pick_latest <repo> <branch> <dir-in-repo> <prefix> <suffix>；输出最新文件名
  local repo="$1" branch="$2" dir="$3" prefix="$4" suffix="$5" _work _d _name
  if [ -z "${GIT_PUSH_CRED:-}" ]; then
    printf '[bk] 拒绝：GIT_PUSH_CRED 为空（备份仓为私有仓，读取亦须凭证）\n' >&2
    return 2
  fi
  [ -n "$repo" ] && [ -n "$branch" ] && [ -n "$dir" ] || {
    printf '[bk] 用法: bk_git_pick_latest <repo> <branch> <dir> <prefix> <suffix>\n' >&2; return 1; }
  _work="$(mktemp -d)"
  if ! git clone -q --depth 1 --branch "$branch" "$(bk_git_url "$repo")" "$_work/r" 2>/dev/null; then
    rm -rf "$_work"
    printf '[bk] git 克隆失败：%s@%s\n' "${repo}" "${branch}" >&2
    return 2
  fi
  _d="$_work/r/${dir}"
  if [ -d "$_d" ]; then
    _name="$(ls -1 "$_d" 2>/dev/null | grep "^${prefix}" | grep "${suffix}$" | sort | tail -1)"
  fi
  rm -rf "$_work"
  [ -n "$_name" ] || return 1
  printf '%s\n' "$_name"
}

# ---- 纯目录快照（BK-03 口径）-----------------------------------------------

bk_keep() {            # 输出保留份数（BK_KEEP env，默认 5；非正整数回退 5）
  local k="${BK_KEEP:-5}"
  case "$k" in ''|*[!0-9]*) k=5 ;; esac
  [ "$k" -ge 1 ] || k=5
  printf '%s\n' "$k"
}

bk_snapshot_prune() {  # bk_snapshot_prune <子域> [主机名]；按 BK_KEEP 保留最新、删更旧
  local sub="$1" host="${2:-$(bk_host_name)}" root d keep
  [ -n "$sub" ] || { printf '[bk] 用法: bk_snapshot_prune <子域> [主机名]\n' >&2; return 1; }
  root="${BK_SNAPSHOT_DIR:-/var/lib/backup-snapshot}"
  d="$root/$sub/$host"
  [ -d "$d" ] || return 0
  keep="$(bk_keep)"
  local old
  while IFS= read -r old; do
    [ -n "$old" ] || continue
    rm -rf -- "${d:?}/${old}" || { printf '[bk] 滚动删除失败: %s/%s\n' "$d" "$old" >&2; return 1; }
  done < <(ls -1 "$d" 2>/dev/null | sort -r | tail -n "+$((keep + 1))")
  return 0
}

bk_snapshot_push() {   # bk_snapshot_push <子域> <文件> [<文件>…]；输出快照目录
  local sub="$1"; shift
  [ -n "$sub" ] && [ $# -ge 1 ] || { printf '[bk] 用法: bk_snapshot_push <子域> <文件>…\n' >&2; return 1; }
  case "$sub" in */*) printf '[bk] 子域不得含 /: %s\n' "$sub" >&2; return 1 ;; esac
  local f
  for f in "$@"; do
    [ -f "$f" ] || { printf '[bk] 快照对象不存在: %s\n' "$f" >&2; return 1; }
  done
  local root host stamp dir n=1
  root="${BK_SNAPSHOT_DIR:-/var/lib/backup-snapshot}"
  host="$(bk_host_name)"
  stamp="$(date +'%Y%m%d-%H%M%S')"
  dir="$root/$sub/$host/$stamp"
  while [ -e "$dir" ]; do n=$((n + 1)); dir="$root/$sub/$host/$stamp-$n"; done
  # 同秒冲突以 -N 后缀命名；同秒超 9 份时字典序与先后序可能不一致（生产节奏跨秒，不触达）
  mkdir -p "$dir" || { printf '[bk] 快照目录创建失败: %s\n' "$dir" >&2; return 1; }
  for f in "$@"; do cp -p -- "$f" "$dir/" || { printf '[bk] 快照复制失败: %s\n' "$f" >&2; return 1; }; done
  (
    cd "$dir" || exit 1
    : > sha256sums.txt
    for f in "$@"; do sha256sum -- "$(basename "$f")" >> sha256sums.txt || exit 1; done
  ) || { printf '[bk] sha256 清单生成失败: %s\n' "$dir" >&2; return 1; }
  bk_snapshot_prune "$sub" "$host" || return 1
  printf '%s\n' "$dir"
  return 0
}

bk_snapshot_list() {   # bk_snapshot_list <子域> [主机名]；输出快照目录绝对路径（新→旧）
  local sub="$1" host="${2:-$(bk_host_name)}" d s
  [ -n "$sub" ] || { printf '[bk] 用法: bk_snapshot_list <子域> [主机名]\n' >&2; return 1; }
  d="${BK_SNAPSHOT_DIR:-/var/lib/backup-snapshot}/$sub/$host"
  [ -d "$d" ] || return 0
  while IFS= read -r s; do
    [ -n "$s" ] || continue
    printf '%s/%s\n' "$d" "$s"
  done < <(ls -1 "$d" 2>/dev/null | sort -r)
  return 0
}

bk_snapshot_latest() { # bk_snapshot_latest <子域> [主机名]；输出最新快照目录；无快照 return 1
  local first
  first="$(bk_snapshot_list "$@" | head -1)"
  [ -n "$first" ] || { printf '[bk] 无快照: %s\n' "$1" >&2; return 1; }
  printf '%s\n' "$first"
}

bk_verify_sha256() {   # bk_verify_sha256 <快照目录>；全量 sha256 校验；缺失/不一致 return 3
  local d="$1"
  { [ -n "$d" ] && [ -d "$d" ]; } || { printf '[bk] 用法: bk_verify_sha256 <快照目录>\n' >&2; return 1; }
  [ -f "$d/sha256sums.txt" ] || { printf '[bk] 缺 sha256sums.txt: %s\n' "$d" >&2; return 3; }
  ( cd "$d" && sha256sum --check --quiet sha256sums.txt ) || {
    printf '[bk] sha256 校验失败: %s\n' "$d" >&2
    return 3
  }
  return 0
}

bk_pre_restore_hook() { # bk_pre_restore_hook <目标文件> <子域> —— 恢复前强制钩子位（默认实现）
  local target="$1" sub="$2" d   # 可覆写函数实现；bk_snapshot_restore 无条件调用本位
  [ -f "$target" ] || return 0   # 目标不存在：无可保护现状，放行
  d="$(bk_snapshot_push "$sub" "$target")" || {
    printf '[bk] pre-restore 快照失败，拒绝恢复\n' >&2
    return 1
  }
  : > "$d/.pre-restore" 2>/dev/null || true
  return 0
}

bk_snapshot_restore() { # bk_snapshot_restore <子域> <快照内文件名> <目标路径> [快照目录]
  local sub="$1" name="$2" target="$3" dir="$4" sha_s sha_t
  { [ -n "$sub" ] && [ -n "$name" ] && [ -n "$target" ]; } || {
    printf '[bk] 用法: bk_snapshot_restore <子域> <快照内文件名> <目标路径> [快照目录]\n' >&2
    return 1
  }
  if [ -n "$dir" ]; then
    [ -d "$dir" ] || { printf '[bk] 快照目录不存在: %s\n' "$dir" >&2; return 1; }
  else
    dir="$(bk_snapshot_latest "$sub")" || return 1
  fi
  bk_verify_sha256 "$dir" || return 3
  [ -f "$dir/$name" ] || { printf '[bk] 快照内无此文件: %s/%s\n' "$dir" "$name" >&2; return 1; }
  if [ -e "$target" ]; then
    bk_pre_restore_hook "$target" "$sub" || { printf '[bk] pre-restore 钩子失败，拒绝恢复\n' >&2; return 1; }
  fi
  mkdir -p -- "$(dirname "$target")" || return 1
  cp -p -- "$dir/$name" "$target.bk-tmp.$$" && mv -f "$target.bk-tmp.$$" "$target" || {
    rm -f -- "$target.bk-tmp.$$" 2>/dev/null
    printf '[bk] 恢复落位失败: %s\n' "$target" >&2
    return 1
  }
  sha_s="$(sha256sum -- "$dir/$name" | cut -d' ' -f1)"
  sha_t="$(sha256sum -- "$target" | cut -d' ' -f1)"
  [ "$sha_s" = "$sha_t" ] || { printf '[bk] 落位后回读不一致: %s\n' "$target" >&2; return 3; }
  printf '%s\n' "$dir"
  return 0
}

# ---- 通道分发（bk_download_file / bk_push_file）----------------------------

bk_download_file() {   # bk_download_file <repo> <branch> <path-in-repo> <outfile>
  local repo="$1" branch="$2" path="$3" out="$4" _work _c
  case "$(bk_mode)" in
    dir)
      printf '[bk] dir 模式无远端下载，改用 bk_snapshot_latest / bk_snapshot_list\n' >&2
      return 64
      ;;
    git)
      # v21-M6 重写：git clone --depth 1 读链路（213 出站代理下 api 写路径 404 规避）
      _work="$(mktemp -d)"
      _c="$(bk_git_url "$repo")"
      if git clone -q --depth 1 --branch "$branch" "$_c" "$_work/r" 2>/dev/null \
         && [ -f "$_work/r/${path}" ]; then
        cp "$_work/r/${path}" "$out"; rm -rf "$_work"; return 0
      fi
      rm -rf "$_work"
      printf '[bk] git 拉取失败：%s@%s:%s\n' "${repo}" "${branch}" "${path}" >&2
      return 2
      ;;
    *)
      # api（默认）：Contents API GET + base64 解码；加固：API 失败 return 2，不再落空文件
      if ! bk_api GET "/repos/${repo}/contents/${path}?ref=${branch}" > "${out}.json.tmp"; then
        rm -f -- "${out}.json.tmp" 2>/dev/null
        return 2
      fi
      python3 -c 'import json,sys,base64; d=json.load(sys.stdin); sys.stdout.write(base64.b64decode(d["content"]).decode("utf-8"))' \
        < "${out}.json.tmp" > "${out}.tmp" \
        || { rm -f -- "${out}.json.tmp" "${out}.tmp" 2>/dev/null; printf '[bk] 响应解码失败：%s\n' "${path}" >&2; return 2; }
      rm -f -- "${out}.json.tmp"
      mv "${out}.tmp" "$out"
      ;;
  esac
}

bk_push_file() {       # bk_push_file <repo> <branch> <path-in-repo> <localfile> <message>
  local repo="$1" branch="$2" path="$3" localfile="$4" msg="$5" _snap _work _c _cid
  local branch_sha b64 blob tree commit
  case "$(bk_mode)" in
    dir)
      printf '[bk] dir 模式无远端推送，改用 bk_snapshot_push\n' >&2
      return 64
      ;;
    git)
      # v21-M6 链路：先落本地快照（失败语义：不阻塞）；无凭证输出 local-snapshot
      _snap="${BK_LOCAL_SNAPSHOT_DIR:-/var/lib/devbox/backup-snapshot}/$(printf '%s' "${repo}/${path}" | tr '/' '_')"
      mkdir -p -- "$(dirname "$_snap")" && cp -- "$localfile" "$_snap" || return 1
      if [ -z "${GIT_PUSH_CRED:-}" ]; then
        printf '[bk] 无推送凭证（GIT_PUSH_CRED=user:token），配置已落本地快照：%s\n' "$_snap" >&2
        printf 'local-snapshot'; return 0
      fi
      _work="$(mktemp -d)"
      _c="$(bk_git_url "$repo")"
      if ! git clone -q --depth 1 --branch "$branch" "$_c" "$_work/r" 2>/dev/null; then
        git init -q "$_work/r" && git -C "$_work/r" checkout -q -b "$branch"
      fi
      mkdir -p -- "$_work/r/$(dirname "$path")"; cp -- "$localfile" "$_work/r/${path}"
      if ( cd "$_work/r" \
           && git add -A -- "$path" \
           && ( git diff --cached --quiet || git -c user.name="${BK_GIT_USER:-devbox-v21}" -c user.email="${BK_GIT_EMAIL:-devbox-v21@local}" commit -qm "$msg" ) \
           && git push -q "https://${GIT_PUSH_CRED}@github.com/${repo}.git" "HEAD:refs/heads/${branch}" ); then
        _cid="$(git -C "$_work/r" rev-parse HEAD 2>/dev/null || printf 'git-pushed')"
        rm -rf "$_work"; printf '%s' "$_cid"
        return 0
      fi
      rm -rf "$_work"
      printf '[bk] git 推送失败（已留本地快照 %s）\n' "$_snap" >&2
      printf 'local-snapshot'; return 0
      ;;
    *)
      # api（默认）：blob→tree→commit→ref（原子、不动其他文件）；输出提交 sha
      [ -n "$(bk_token)" ] || {
        printf '[bk] 缺少备份仓 token（GH_TOKEN / deploy/gw-deploy.env / %s）\n' "$BK_TOKEN_FILE" >&2
        return 1
      }
      branch_sha="$(bk_api GET "/repos/${repo}/branches/${branch}" | python3 -c "import json,sys;print(json.load(sys.stdin)['commit']['sha'])")" \
        || { printf '[bk] 取分支头失败：%s@%s\n' "${repo}" "${branch}" >&2; return 2; }
      b64="$(base64 -w0 "$localfile")"
      blob="$(bk_api POST "/repos/${repo}/git/blobs" "{\"content\":\"${b64}\",\"encoding\":\"base64\"}" | python3 -c "import json,sys;print(json.load(sys.stdin)['sha'])")" \
        || { printf '[bk] 建 blob 失败\n' >&2; return 2; }
      tree="$(bk_api POST "/repos/${repo}/git/trees" "{\"base_tree\":\"${branch_sha}\",\"tree\":[{\"path\":\"${path}\",\"mode\":\"100644\",\"type\":\"blob\",\"sha\":\"${blob}\"}]}" | python3 -c "import json,sys;print(json.load(sys.stdin)['sha'])")" \
        || { printf '[bk] 建 tree 失败\n' >&2; return 2; }
      commit="$(bk_api POST "/repos/${repo}/git/commits" "{\"message\":\"${msg}\",\"tree\":\"${tree}\",\"parents\":[\"${branch_sha}\"]}" | python3 -c "import json,sys;print(json.load(sys.stdin)['sha'])")" \
        || { printf '[bk] 建 commit 失败\n' >&2; return 2; }
      bk_api PATCH "/repos/${repo}/git/refs/heads/${branch}" "{\"sha\":\"${commit}\"}" >/dev/null \
        || { printf '[bk] 推 ref 失败\n' >&2; return 2; }
      printf '%s' "$commit"
      ;;
  esac
}
