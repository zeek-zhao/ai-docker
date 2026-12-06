#!/usr/bin/env bash
# 08-source-policy.sh —— v11 A1~A4：启动期动态源探测与注入
# 由 entrypoint.sh 在 start_base（dev 用户就绪）之后、start_dsh/start_magpie 之前调用。
# 探测三端点（每端点 4s 超时、重试 1 次），按决策矩阵生成源策略：
#   ┌────────┬────────┬──────────────────────────────────────────────┐
#   │ GitHub │ npmjs  │ 决策                                          │
#   ├────────┼────────┼──────────────────────────────────────────────┤
#   │ 通     │ 通     │ 官方源；github: 直连                          │
#   │ 不通   │ 通     │ npm 官方；github: 走 GH_PROXY_PREFIX（可配置） │
#   │ 不通   │ 不通   │ 全部走国内镜像；github: 走代理前缀             │
#   │ 全失败 │ —      │ 回落国内镜像并告警（安全侧：宁用镜像不卡启动） │
#   └────────┴────────┴──────────────────────────────────────────────┘
# 显式 NPM_REGISTRY / SOURCE_POLICY(official|mirror) 环境变量优先于探测结果。
# 产物：
#   /var/lib/devbox/source-policy.env  (600，每次启动重算)
#   ~/.npmrc / ~/.bunfig.toml          (属主 dev，覆盖 npm 与 pnpm / bun)
# 全局变量（供 50-magpie / 60-dsh 注入子进程，供 80-services 输出 SERVICES.md）：
#   SOURCE_POLICY_MODE / SOURCE_NPM_REGISTRY / SOURCE_GH_DIRECT /
#   SOURCE_GH_PROXY_PREFIX / SOURCE_HTTP_PROXY / SOURCE_HTTPS_PROXY / SOURCE_NO_PROXY
# shellcheck source=/dev/null

SOURCE_NO_PROXY="127.0.0.1,localhost,.local,100.64.0.0/10"

# 端点探测（4s 超时，重试 1 次；探测只判可达）。定义在函数外便于隔离测试注入假探测。
# $1=url → 0=可达
_probe() {
  curl -fsS -m 4 -o /dev/null "$1" 2>/dev/null && return 0
  sleep 1
  curl -fsS -m 4 -o /dev/null "$1" 2>/dev/null && return 0
  return 1
}

start_source_policy() {
  local SP_DIR="/var/lib/devbox"
  local SP_FILE="$SP_DIR/source-policy.env"
  mkdir -p "$SP_DIR"

  # ---------- 1) 端点探测 ----------
  local GH_OK=0 NPM_OK=0 MIRROR_OK=0
  _probe "https://api.github.com"              && GH_OK=1
  _probe "https://registry.npmjs.org"          && NPM_OK=1
  _probe "https://registry.npmmirror.com"      && MIRROR_OK=1
  local GH_STATE=npm_FAIL NPM_STATE=FAIL MIRROR_STATE=FAIL
  [ "$GH_OK" = 1 ] && GH_STATE=ok
  [ "$NPM_OK" = 1 ] && NPM_STATE=ok
  [ "$MIRROR_OK" = 1 ] && MIRROR_STATE=ok

  # ---------- 2) 决策（显式覆盖 > 探测矩阵 > 全失败回落镜像） ----------
  local MODE REG GH_DIRECT GH_PREFIX
  GH_PREFIX="${GH_PROXY_PREFIX:-}"
  case "${SOURCE_POLICY:-}" in
    official|mirror)
      MODE="manual-${SOURCE_POLICY}"
      if [ "$SOURCE_POLICY" = official ]; then REG="https://registry.npmjs.org"; GH_DIRECT=1
      else REG="https://registry.npmmirror.com"; GH_DIRECT=0; fi
      ;;
    *)
      if [ -n "${NPM_REGISTRY:-}" ]; then
        MODE="manual-env-registry"; REG="$NPM_REGISTRY"
        [ "$GH_OK" = 1 ] && GH_DIRECT=1 || GH_DIRECT=0
      elif [ "$NPM_OK" = 1 ] && [ "$GH_OK" = 1 ]; then
        MODE="official"; REG="https://registry.npmjs.org"; GH_DIRECT=1
      elif [ "$NPM_OK" = 1 ]; then
        MODE="official-gh-proxy"; REG="https://registry.npmjs.org"; GH_DIRECT=0
      elif [ "$MIRROR_OK" = 1 ]; then
        MODE="mirror-gh-proxy"; REG="https://registry.npmmirror.com"; GH_DIRECT=0
      else
        MODE="mirror-fallback"; REG="https://registry.npmmirror.com"; GH_DIRECT=0
        log "警告：三端点全部探测失败（github/npmjs/npmmirror 均不可达），默认回落国内镜像源 $REG；安装类操作可能仍失败，请检查容器出网"
      fi
      ;;
  esac
  # 代理环境变量：仅当用户显式提供（values/env 的 GH_PROXY）才注入；代理前缀不等于代理环境变量
  local HTTP_PROXY_V="${GH_PROXY:-}" HTTPS_PROXY_V="${GH_PROXY:-}"

  # ---------- 3) 落盘策略（600，每次启动重算） ----------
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
SOURCE_PROBED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
EOF
  chmod 600 "$SP_FILE"

  # ---------- 4) 写 dev 用户包管理器配置（覆盖 npm / pnpm / bun） ----------
  local HOME_DEV="/home/${DEV_USER:-dev}"
  if [ -d "$HOME_DEV" ]; then
    printf 'registry=%s\nstore-dir=%s/.pnpm-store\n' "$REG" "$HOME_DEV" > "$HOME_DEV/.npmrc"
    printf '[install]\nregistry = "%s"\n' "$REG" > "$HOME_DEV/.bunfig.toml"
    chown "${DEV_USER:-dev}:${DEV_USER:-dev}" "$HOME_DEV/.npmrc" "$HOME_DEV/.bunfig.toml" 2>/dev/null || true
  fi

  # ---------- 5) 导出全局变量（后续模块 50/60/80 使用） ----------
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

  log "源策略（v11 探测）：mode=$MODE registry=$REG github=$GH_STATE npmjs=$NPM_STATE npmmirror=$MIRROR_STATE gh_direct=$GH_DIRECT gh_proxy_prefix=${GH_PREFIX:-<空>}（明细 $SP_FILE）"
}
