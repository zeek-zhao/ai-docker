# =============================================================================
# credentials.sh —— 凭证注入通道统一约定（CFG-4，docs/13.2 §5.3/§8；T-11 批次一 2026-12-14）
#
# 三级通道（通道选择逻辑，顺序固定）：
#   1) env        —— 宿主 env 直接值（VAR 本身；kit 形态经 docker run -e VAR=... 注入同属此级）
#   2) token 文件 —— VAR_FILE 指针（env 可覆盖路径）→ 默认命名归一路径（渲染产物/手工放置）
#   3) manual     —— 以上皆空且 stdin 为 tty 且 ALLOW_CRED_PROMPT=1：read -rs 静默读取（输入不回显）；
#                    非交互环境（CI/管道）不提示、直接 return 1（不挂起）
#
# 命名归一（三处口径归一，docs/13.2 §4.4）：
#   BK_TOKEN_FILE    默认 ~/.config/magpie-gw/backup.token    （backup-lib 系消费）
#   TS_API_KEY_FILE  默认 ~/.config/devbox/tailscale-api-key  （devbox TS 形态消费；
#                     与 devbox-ssh config/manifest.yaml TS 凭证条目渲染 target 同名）
#   credentials-lib.sh（devbox-ssh 生成侧，AGENTS §3.6）不受影响：本库只统一「消费通道」
#   读取约定，不替代其生成/持久化逻辑，不实现第二套凭证生成。
#
# 契约红线（与 credentials-lib 同款纪律）：
#   · stdout 只出凭证值（调用方 val="$(cred_channel_get ...)" 捕获）；日志/报错一律 stderr。
#   · 日志/报错不得回显任何明文凭证（只出键名与路径）。
#   · 逐级落空 return 1，调用方必须有守卫（docs/13.2 §6.3 同款要求）。
#
# 用法：source 本文件后调用 cred_channel_get <VAR> <FILE_VAR> <default_file>
#       或便捷封装 cred_bk_token / cred_ts_api_key。
# 依赖：bash（read -rs；kit 镜像含 bash）；无其他外部依赖。
# =============================================================================

# cred_channel_get <VAR> <FILE_VAR> <default_file>
#   stdout=凭证值；三级通道均未取得值 return 1（stderr 指引，不含值）。
cred_channel_get() {
  local var="$1" filevar="$2" default_file="$3" val="" pf=""
  [ -n "$var" ] && [ -n "$filevar" ] && [ -n "$default_file" ] || {
    printf '[cred] 用法: cred_channel_get <VAR> <FILE_VAR> <default_file>\n' >&2
    return 1
  }
  # 1) env 直值（宿主 env 或 kit env 注入）
  eval "val=\"\${${var}:-}\""
  if [ -n "$val" ]; then printf '%s' "$val"; return 0; fi
  # 2) token 文件：VAR_FILE 指针优先，缺省走命名归一路径（渲染产物/手工放置）
  eval "pf=\"\${${filevar}:-$default_file}\""
  if [ -s "$pf" ]; then
    val="$(tr -d '\r\n' < "$pf")"
    if [ -n "$val" ]; then printf '%s' "$val"; return 0; fi
  fi
  # 3) manual 交互（可选启用：ALLOW_CRED_PROMPT=1 且交互 tty；静默读取不回显）
  if [ "${ALLOW_CRED_PROMPT:-0}" = "1" ] && [ -t 0 ]; then
    printf '[cred] 未取得 %s（env 与 %s=%s 均空），请输入（输入不回显）: ' "$var" "$filevar" "$pf" >&2
    if IFS= read -rs val; then printf '\n' >&2; fi
    if [ -n "$val" ]; then printf '%s' "$val"; return 0; fi
  fi
  printf '[cred] %s 三级通道均未取得值（env → %s（默认 %s）→ manual）；请经 env、%s 或渲染产物提供。\n' \
    "$var" "$filevar" "$default_file" "$filevar" >&2
  return 1
}

# 便捷封装（命名归一默认值；VAR_FILE env 可覆盖）：
#   cred_bk_token   → GH_TOKEN 三级通道（backup-lib 系；默认 ~/.config/magpie-gw/backup.token）
cred_bk_token() {
  cred_channel_get GH_TOKEN BK_TOKEN_FILE "${HOME:-}/.config/magpie-gw/backup.token"
}

#   cred_ts_api_key → TS_API_KEY 三级通道（devbox TS 形态；默认 ~/.config/devbox/tailscale-api-key）
cred_ts_api_key() {
  cred_channel_get TS_API_KEY TS_API_KEY_FILE "${HOME:-}/.config/devbox/tailscale-api-key"
}
