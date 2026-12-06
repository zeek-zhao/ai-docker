#!/usr/bin/env bash
# =============================================================================
# release.sh —— 提交/推送发布封装（v8 迭代 · 凭证封装）
#
# 用途：把"配置 git 身份 + 提交 + 推送 main"封装成标准入口；凭证全部来自环境变量，
#       本脚本不含任何明文 token/口令，TOKEN 仅 push 时临时注入远端 URL，不写入 .git/config。
# 每次调用（凭证存于本地 local/release.env，不入库）：
#   source local/release.env && develop/devbox/workbuddy/scripts/release.sh "<提交信息>"
# 也可纯环境变量方式（不落文件）：
#   OWNER=.. TOKEN=.. GIT_NAME=.. GIT_EMAIL=.. ./release.sh "<提交信息>"
#
# 参数：$1 提交信息（必填）；$2 可选，指定提交范围（默认 -A 全部）。
# 安全：不回显 TOKEN；push 失败时不打印含 token 的 URL。
# =============================================================================
set -euo pipefail

MSG="${1:-}"
[ -n "$MSG" ] || { echo "[release] 用法：release.sh \"<提交信息>\" [路径]" >&2; exit 1; }
 SCOPE="${2:--A}"   # 默认提交全部变更

: "${OWNER:?需要 OWNER 环境变量}"
: "${TOKEN:?需要 TOKEN 环境变量}"
: "${GIT_NAME:?需要 GIT_NAME 环境变量}"
: "${GIT_EMAIL:?需要 GIT_EMAIL 环境变量}"

REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$REPO_ROOT"

# 1) 身份：仅本仓库局部配置，不污染全局
git config user.name "$GIT_NAME"
git config user.email "$GIT_EMAIL"

# 2) 暂存 + 提交
git add "$SCOPE"
if git diff --cached --quiet; then
  echo "[release] 无待提交变更，跳过 commit"
else
  git commit -m "$MSG"
  echo "[release] 已提交：$MSG"
fi

# 3) 推送：临时注入 token 的 URL，推完即从 .git/config 移除痕迹（实际从未写入 remote 配置）
PUSH_URL="https://${OWNER}:${TOKEN}@github.com/zeek-zhao/ai-docker.git"
echo "[release] 推送到 origin/main ..."
if git push "$PUSH_URL" HEAD:main >/dev/null 2>&1; then
  echo "[release] 推送成功"
else
  echo "[release] 推送失败（请检查网络/权限；token 已脱敏）" >&2
  exit 1
fi
unset PUSH_URL
