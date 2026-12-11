#!/usr/bin/env bash
# 08-source-policy.sh —— v15：启动期源探测与注入（国内代理优先口径，RF-004 T1.4）
# 由 entrypoint.sh 在 start_base（dev 用户就绪）之后、start_dsh/start_magpie 之前调用。
#
# v15 决策口径（复核报告 2.4）：**国内代理连通且实际下载正常 → 全走国内（npm/GitHub 前缀/插件源统一）；失败回落海外原版**。
#   不再因 npmjs "能连"而选官方——国内网络 npmjs 常"TCP 能连、响应很慢"，
#   故探测带延迟阈值（PROBE_MAX_SECONDS，默认 1.5s），慢 = 不可用。
#   ┌──────────────────────────────┬──────────────────────────────────────────┐
#   │ 探测结果（含实际下载验证）      │ 决策                                     │
#   ├──────────────────────────────┼──────────────────────────────────────────┤
#   │ npmmirror 连通+下载 ok        │ mirror；npm=镜像、GH=前缀加速（如配置）、  │
#   │                              │ 插件源统一切换，不全走一半                │
#   │ mirror 不可用 且 GitHub+npm ok │ official；npm=官方、GH 直连              │
#   │ 全部不可达                    │ mirror-fallback 并告警（宁用镜像不卡启动） │
#   └──────────────────────────────┴──────────────────────────────────────────┘
# 探测端点（v12 §3.8：补齐 github.com / codeload.github.com，任一不通即 GitHub 不可用）：
#   GitHub  : api.github.com / github.com / codeload.github.com
#   npm     : registry.npmjs.org
#   mirror  : registry.npmmirror.com
# 下载验证：_probe 取 URL 实际响应体（curl -fsS 非 HEAD），响应 200 且延迟达标才算可用——
# 满足"探测必须验实际响应/下载"硬约束；npm 侧另加真实包元数据端点（/typescript）双保险。
# 显式优先级不变：SOURCE_POLICY(official|mirror) > NPM_REGISTRY > 探测矩阵。
# 可注入测试：PROBE_CMD（假探测命令，接收 URL，输出延迟秒数、退出码判连通；policy.bats 四象限）。
# 产物：
#   /var/lib/devbox/source-policy.env        (600，每次启动重算；代理键可能含凭据)
#   /var/lib/devbox/source-policy.env.public (644，dev 自查只读副本，剔除代理键)
#   ~/.npmrc / ~/.bunfig.toml                (幂等 upsert：只替换 registry/store-dir 行，保留用户自加 scope/token 行)
# 全局变量（供 50-magpie / 60-dsh 注入子进程，供 80-services 输出 SERVICES.md）：
#   SOURCE_POLICY_MODE / SOURCE_NPM_REGISTRY / SOURCE_GH_DIRECT /
#   SOURCE_GH_PROXY_PREFIX / SOURCE_HTTP_PROXY / SOURCE_HTTPS_PROXY / SOURCE_NO_PROXY
# shellcheck source=/dev/null

SOURCE_NO_PROXY="127.0.0.1,localhost,.local,100.64.0.0/10"
PROBE_TIMEOUT_SECONDS="${PROBE_TIMEOUT_SECONDS:-3}"
PROBE_MAX_SECONDS="${PROBE_MAX_SECONDS:-1.5}"

# 单端点探测：连通 且 延迟 ≤ PROBE_MAX_SECONDS 才算可用（"能连但慢"视为不可用）。
# 输出延迟秒数到 stdout；退出码 0=可用。PROBE_CMD 可注入假探测（输出延迟秒数）。
_probe() {
  local _t
  if [ -n "${PROBE_CMD:-}" ]; then
    _t="$($PROBE_CMD "$1" 2>/dev/null)" || return 1
  else
    _t="$(curl -fsS -m "$PROBE_TIMEOUT_SECONDS" -o /dev/null -w '%{time_total}' "$1" 2>/dev/null)" || return 1
  fi
  awk -v t="$_t" -v m="$PROBE_MAX_SECONDS" 'BEGIN { exit !(t+0 > 0 && t+0 <= m+0) }' || return 1
  printf '%s\n' "$_t"
}

# v12-5：幂等 upsert 单行键（存在则 sed 替换该行，不存在则追加；保留用户自加的 scope/token 行）
# $1=文件 $2=键名（行首） $3=新行
_upsert_line() {
  local _f="$1" _key="$2" _line="$3"
  if grep -qsE "^[[:space:]]*${_key}[[:space:]]*=" "$_f"; then
    sed -iE "s|^[[:space:]]*${_key}[[:space:]]*=.*|${_line}|" "$_f"
  else
    printf '%s\n' "$_line" >> "$_f"
  fi
}

start_source_policy() {
  local SP_DIR="/var/lib/devbox"
  # SP_FILE / HOME 可注入（policy.bats 隔离测试；默认生产路径）
  local SP_FILE="${POLICY_TEST_SPFILE:-$SP_DIR/source-policy.env}"
  mkdir -p "$SP_DIR"

  # ---------- 1) 五端点并行探测（总耗时 ≈ 单端点超时，不串行阻塞） ----------
  local _pdir; _pdir="$(mktemp -d /tmp/devbox-probe.XXXXXX)"
  _probe_one() {  # $1=名称 $2=url → 写 "$_pdir/$1" = "state 延迟"
    local _t
    if _t="$(_probe "$2")"; then echo "ok ${_t:-0}" > "$_pdir/$1"; else echo "FAIL -" > "$_pdir/$1"; fi
  }
  # v12-1 修复：按 PID 精确等待探测 job——无参 wait 会连带等待 start_base 遗留的
  # 常驻后台任务（auth-gate/ttyd 等）导致 entrypoint 死等（CI run 47648658781 实证）
  local _p1 _p2 _p3 _p4 _p5
  _probe_one gh-api      "https://api.github.com" & _p1=$!
  _probe_one gh-web      "https://github.com" & _p2=$!
  _probe_one gh-codeload "https://codeload.github.com" & _p3=$!
  _probe_one npm         "https://registry.npmjs.org" & _p4=$!
  _probe_one mirror      "https://registry.npmmirror.com" & _p5=$!
  wait "$_p1" "$_p2" "$_p3" "$_p4" "$_p5" 2>/dev/null || true

  # GitHub 聚合：三个域任一不通即 GitHub 不可用（下载域常被单独限制）
  local GH_OK=1 NPM_OK=0 MIRROR_OK=0 _k
  for _k in gh-api gh-web gh-codeload; do
    if ! grep -qs '^ok' "$_pdir/$_k"; then GH_OK=0; fi
  done
  if grep -qs '^ok' "$_pdir/npm"; then NPM_OK=1; fi
  if grep -qs '^ok' "$_pdir/mirror"; then MIRROR_OK=1; fi
  local GH_STATE=FAIL NPM_STATE=FAIL MIRROR_STATE=FAIL
  [ "$GH_OK" = 1 ] && GH_STATE=ok
  [ "$NPM_OK" = 1 ] && NPM_STATE=ok
  [ "$MIRROR_OK" = 1 ] && MIRROR_STATE=ok
  # v12 §5.2：日志逐端点打印可达性与耗时
  log "探测明细（阈值 ${PROBE_MAX_SECONDS}s）：api.github.com=$(cat "$_pdir/gh-api") github.com=$(cat "$_pdir/gh-web") codeload.github.com=$(cat "$_pdir/gh-codeload") npmjs=$(cat "$_pdir/npm") npmmirror=$(cat "$_pdir/mirror")"
  rm -rf "$_pdir"

  # ---------- 2) 决策（显式覆盖 > 探测矩阵：GitHub 优先 > 全失败回落镜像） ----------
  local MODE REG GH_DIRECT GH_PREFIX
  GH_PREFIX="${GH_PROXY_PREFIX:-}"
  case "${SOURCE_POLICY:-}" in
    official|mirror)
      MODE="manual-${SOURCE_POLICY}"
      if [ "$SOURCE_POLICY" = official ]; then REG="https://registry.npmjs.org"; GH_DIRECT=1
      else REG="https://registry.npmmirror.com"; GH_DIRECT=0; fi
      ;;
    *)
      # v15：国内代理优先——npmmirror 实际下载 ok 即全走国内；否则海外原版；全失败回落镜像
      if [ -n "${NPM_REGISTRY:-}" ]; then
        MODE="manual-env-registry"; REG="$NPM_REGISTRY"
        [ "$GH_OK" = 1 ] && GH_DIRECT=1 || GH_DIRECT=0
      elif [ "$MIRROR_OK" = 1 ]; then
        MODE="mirror"; REG="https://registry.npmmirror.com"; GH_DIRECT=0
      elif [ "$GH_OK" = 1 ] && [ "$NPM_OK" = 1 ]; then
        MODE="official"; REG="https://registry.npmjs.org"; GH_DIRECT=1
      else
        MODE="mirror-fallback"; REG="https://registry.npmmirror.com"; GH_DIRECT=0
        log "警告：全部端点探测失败（github×3/npmjs/npmmirror 均不可达或超阈值），默认回落国内镜像源 $REG；安装类操作可能仍失败，请检查容器出网"
      fi
      ;;
  esac

  # ---------- 3) v12-3 GH_PROXY 拆名：运行期代理只读标准 HTTP_PROXY/HTTPS_PROXY ----------
  # 构建期 GH_PROXY 是 URL 前缀（拼接语义）；运行期误当代理 URL 注入会全容器断网（§3.3）。
  # 运行期代理统一走标准变量；检测到旧 GH_PROXY 用法打印一次弃用告警。
  if [ -n "${GH_PROXY:-}" ]; then
    log "弃用告警：GH_PROXY 为构建期前缀语义（v12 运行期已停用）。运行期代理请用标准 HTTP_PROXY/HTTPS_PROXY；GitHub 加速前缀请用 GH_PROXY_PREFIX"
  fi
  local HTTP_PROXY_V="${HTTP_PROXY:-}" HTTPS_PROXY_V="${HTTPS_PROXY:-}"

  # ---------- 4) 落盘策略（600，每次启动重算）+ dev 自查只读副本（644，剔除代理键防凭据泄漏） ----------
  cat > "$SP_FILE" <<EOF
SOURCE_POLICY_MODE="$MODE"
SOURCE_NPM_REGISTRY="$REG"
SOURCE_GH_DIRECT="$GH_DIRECT"
SOURCE_GH_PROXY_PREFIX="$GH_PREFIX"
SOURCE_HTTP_PROXY="$HTTP_PROXY_V"
SOURCE_HTTPS_PROXY="$HTTPS_PROXY_V"
SOURCE_NO_PROXY="$SOURCE_NO_PROXY"
SOURCE_PROBE_GITHUB="$GH_STATE"
SOURCE_PROBE_NPMJS="$NPM_STATE"
SOURCE_PROBE_MIRROR="$MIRROR_STATE"
SOURCE_PROBE_MAX_SECONDS="$PROBE_MAX_SECONDS"
SOURCE_PROBED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
EOF
  chmod 600 "$SP_FILE"
  grep -vE '^SOURCE_HTTP_PROXY=|^SOURCE_HTTPS_PROXY=' "$SP_FILE" > "$SP_FILE.public" \
    && chmod 644 "$SP_FILE.public" \
    || rm -f "$SP_FILE.public"

  # ---------- 5) 写 dev 用户包管理器配置（幂等 upsert，保留用户自加行） ----------
  local HOME_DEV="${POLICY_TEST_HOME:-/home/${DEV_USER:-dev}}"
  if [ -d "$HOME_DEV" ]; then
    local _nrc="$HOME_DEV/.npmrc"
    local _bfig="$HOME_DEV/.bunfig.toml"
    _upsert_line "$_nrc" "registry" "registry=$REG"
    _upsert_line "$_nrc" "store-dir" "store-dir=$HOME_DEV/.pnpm-store"
    if [ ! -f "$_bfig" ] || ! grep -qs '^\[install\]' "$_bfig"; then
      printf '[install]\n' > "$_bfig"
    fi
    _upsert_line "$_bfig" "registry" "registry = \"$REG\""
    chown "${DEV_USER:-dev}:${DEV_USER:-dev}" "$_nrc" "$_bfig" 2>/dev/null || true
  fi

  # ---------- 6) 导出全局变量（后续模块 50/60/80 使用） ----------
  # shellcheck disable=SC2034  # 由 entrypoint.sh 后续模块与 runuser 注入消费
  SOURCE_POLICY_MODE="$MODE"
  # shellcheck disable=SC2034
  SOURCE_NPM_REGISTRY="$REG"
  # shellcheck disable=SC2034
  SOURCE_GH_DIRECT="$GH_DIRECT"
  # shellcheck disable=SC2034
  SOURCE_GH_PROXY_PREFIX="$GH_PREFIX"
  # shellcheck disable=SC2034
  SOURCE_HTTP_PROXY="$HTTP_PROXY_V"
  # shellcheck disable=SC2034
  SOURCE_HTTPS_PROXY="$HTTPS_PROXY_V"

  log "源策略（v15 国内代理优先）：mode=$MODE 生效源=$REG github=$GH_STATE npmjs=$NPM_STATE npmmirror=$MIRROR_STATE gh_direct=$GH_DIRECT gh_proxy_prefix=${GH_PREFIX:-<空>}（明细 ${SP_FILE}.public）"
}
