#!/usr/bin/env bash
# 代码目录：solutions/devbox/tools/ops/upgrade.sh
# 分支：deploy/workbuddy
# =============================================================================
# upgrade.sh —— DevBox 运行期一键升级（TD-009/T13.7/D34）
# 文档编号：RT-003 · 版本：v1.1 · 2026-12-06 · 维护人：zeek.zhao
# 通道：Tailscale（pkgs.tailscale.com stable）/ DSH（npm dist-tag latest）
#       / Magpie（WP-004：二进制来自 ghcr.io/yetone/magpie:<版本> 官方镜像，运行期只探测提示
#       重建镜像，不直接替换二进制）/ DSH 插件（plugin-version-match.sh 按 DSH 新版本自动匹配重装）。
#       镜像级升级仍走 CI 构建期 auto-latest。
# ⚠ v10 V5 明确口径：运行期升级【非持久】——本脚本对容器文件系统的改动（npm -g、tailscale update）
#   在容器重建/镜像升级/换机后即回滚；真正的版本升级必须走 CI 重建镜像。
# 用法：upgrade.sh [--check]   # --check 只探测版本不执行（含当前镜像 versions.json vs 上游最新对照）
# 注意：需容器可出外网；升级 dsh/magpie 后自动重启对应服务（不中断 Caddy/网关）
# =============================================================================
set -uo pipefail

TS_API='https://pkgs.tailscale.com/stable/?mode=json'
MAGPIE_REPO='yetone/magpie'
NODE_BIN_DIR="$(ls -d /opt/nvm/versions/node/*/bin 2>/dev/null | sort -V | tail -1)"
PROFILES_HOME="${HOME:-/home/dev}"
WEB_PROFILE="${PROFILES_HOME}/.dsh/profiles/web"
MATCH_TOOL="/usr/local/share/devbox/tools/build/plugin-version-match.sh"
CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

log() { printf '[upgrade] %s\n' "$*"; }
warn() { printf '[upgrade][warn] %s\n' "$*" >&2; }

# R21：dsh/npm 都在 NVM bin（env node 需要 PATH），统一注入
export PATH="${NODE_BIN_DIR}:${PATH}"
DSH_NPM_PKG='@deepseek-ai/dsh'

# ---------- 版本探测 ----------
cur_tailscale="$(tailscale version 2>/dev/null | head -1 || echo unknown)"
cur_dsh="$("$NODE_BIN_DIR/dsh" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[^ ]*' | head -1 || echo unknown)"
cur_magpie="$(magpie version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || magpie --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' | head -1 || echo unknown)"

new_tailscale="$(curl -fsSL "$TS_API" 2>/dev/null | grep -o '"Version": *"[^"]*"' | head -1 | cut -d'"' -f4 || true)"
new_dsh="$(npm view ${DSH_NPM_PKG} dist-tags.latest 2>/dev/null || true)"
new_magpie="$(curl -fsSL "https://api.github.com/repos/${MAGPIE_REPO}/releases/latest" 2>/dev/null | grep -o '"tag_name": *"[^"]*"' | head -1 | cut -d'"' -f4 || true)"

log "当前版本: tailscale=${cur_tailscale} dsh=${cur_dsh} magpie=${cur_magpie}"
log "最新版本: tailscale=${new_tailscale:-探测失败} dsh=${new_dsh:-探测失败} magpie=${new_magpie:-探测失败}"
# v10 V5：--check 输出镜像构建期记录的版本（versions.json）与运行期实装版本对照，暴露漂移
if [ -f /opt/devbox/versions.json ]; then
  IMG_DSH="$(python3 -c 'import json;print(json.load(open("/opt/devbox/versions.json")).get("dsh_version",""))' 2>/dev/null || true)"
  IMG_MP="$(python3 -c 'import json;print(json.load(open("/opt/devbox/versions.json")).get("magpie_version",""))' 2>/dev/null || true)"
  log "镜像记录（/opt/devbox/versions.json）: dsh=${IMG_DSH:-缺失} magpie=${IMG_MP:-缺失}"
  [ -n "${IMG_DSH:-}" ] && [ "${IMG_DSH}" != "${cur_dsh}" ] && warn "运行期 DSH 已偏离镜像记录（${IMG_DSH} → ${cur_dsh}）：容器重建后即回滚到镜像版本"
  [ -n "${IMG_MP:-}" ] && [ "${IMG_MP}" != "${cur_magpie}" ] && warn "运行期 Magpie 已偏离镜像记录（${IMG_MP} → ${cur_magpie}）：容器重建后即回滚到镜像版本"
else
  warn "缺 /opt/devbox/versions.json（旧镜像），无法对照镜像记录版本"
fi
[ "$CHECK_ONLY" = "1" ] && { warn "口径提醒（V5）：运行期升级非持久，容器重建即回滚；真升级须重建镜像（CI auto-latest）"; exit 0; }

# ---------- 1) Tailscale（官方自带 update；无则跳过提示走镜像升级） ----------
if [ -n "$new_tailscale" ] && [ "$new_tailscale" != "$cur_tailscale" ]; then
  if tailscale update 2>/dev/null; then
    log "Tailscale 已升级 → $(tailscale version 2>/dev/null | head -1)"
  else
    warn "tailscale update 不可用（容器用户态安装形态），走镜像级升级：CI 构建 TAILSCALE_VERSION=auto"
  fi
else
  log "Tailscale 已是最新"
fi

# ---------- 2) DSH（npm 全局升级） ----------
if [ -n "$new_dsh" ] && [ -n "$NODE_BIN_DIR" ] && [ "$new_dsh" != "$cur_dsh" ]; then
  if npm install -g ${DSH_NPM_PKG}@latest >/dev/null 2>&1; then
    log "DSH 已升级 → $("$NODE_BIN_DIR/dsh" --version 2>/dev/null | head -1)"
    DSH_UPGRADED=1
  else
    warn "DSH npm 升级失败，保留旧版本"
  fi
else
  log "DSH 已是最新（或探测失败）"
fi

# ---------- 3) Magpie（WP-004：二进制来自官方版本镜像，运行期不直接替换） ----------
# 旧逻辑从 GitHub release 下载二进制替换，与镜像化不一致（版本会漂移、不可追溯）。
# 新策略：探测到新版本只记录并提示「重建镜像」，二进制版本由构建期 ARG MAGPIE_VERSION 固定。
if [ -n "$new_magpie" ] && [ "$new_magpie" != "$cur_magpie" ]; then
  log "Magpie 有新版本 ${new_magpie}（当前 ${cur_magpie}）"
  warn "Magpie 二进制来自 ghcr.io/yetone/magpie:<版本>（构建期固定），运行期不直接替换。"
  warn "真升级须重建镜像（运行期改动重建即回滚）：cd solutions/devbox && MAGPIE_VERSION=${new_magpie#v} WB_TARGET=final ../../develop/devbox/workbuddy/scripts/build-workbuddy.sh"
  MAGPIE_UPGRADED=0
else
  log "Magpie 已是最新（或探测失败）——当前 ${cur_magpie}"
fi

# ---------- 4) DSH 插件自动匹配升级（plugin-version-match.sh 按新 DSH 版本） ----------
if [ -f "$MATCH_TOOL" ] && [ -f "${WEB_PROFILE}/package.json" ] && [ -n "$new_dsh" ]; then
  log "开始插件版本自动匹配（目标 DSH=${new_dsh}）"
  TMP_PK="${WEB_PROFILE}/package.json.upgrade"
  cp "${WEB_PROFILE}/package.json" "$TMP_PK"
  for PKG in $(python3 -c "import json;print('\n'.join(json.load(open('${WEB_PROFILE}/package.json'))['dependencies'].keys()))" 2>/dev/null); do
    BEST="$("$MATCH_TOOL" "$PKG" --dsh "$new_dsh" 2>/dev/null | grep -oE '推荐[:：] *[^ ]+' | awk '{print $2}' | tail -1)"
    [ -z "$BEST" ] && BEST="$("$MATCH_TOOL" "$PKG" --dsh "$new_dsh" --json 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin).get('recommended',''))" 2>/dev/null)"
    if [ -n "$BEST" ] && [ "$BEST" != "none" ]; then
      python3 - "$TMP_PK" "$PKG" "$BEST" <<'EOF'
import json,sys
p,k,v=sys.argv[1],sys.argv[2],sys.argv[3]
d=json.load(open(p)); d['dependencies'][k]=v
json.dump(d,open(p,'w'),indent=2,ensure_ascii=False)
EOF
      log "  插件 ${PKG} → ${BEST}"
    else
      log "  插件 ${PKG} 无兼容版本，保留现值"
    fi
  done
  mv "$TMP_PK" "${WEB_PROFILE}/package.json"
  if command -v pnpm >/dev/null 2>&1 || [ -x "$NODE_BIN_DIR/pnpm" ]; then
    (cd "$WEB_PROFILE" && PATH="$NODE_BIN_DIR:$PATH" pnpm install --prefer-offline >/dev/null 2>&1) \
      && log "插件依赖安装完成" || warn "pnpm install 失败，插件依赖未更新"
  fi
else
  warn "跳过插件匹配（缺 ${MATCH_TOOL} 或 web profile 或 DSH 版本探测失败）"
fi

# ---------- 5) 服务重启（dsh/magpie 后台进程；Caddy/网关不动） ----------
RESTART_NOTE=""
if [ "${DSH_UPGRADED:-0}" = "1" ]; then
  PID="$(pgrep -f 'dsh web' | head -1)"; [ -n "$PID" ] && kill "$PID" 2>/dev/null && RESTART_NOTE="${RESTART_NOTE} dsh"
  rm -f /tmp/dsh-web.log  # M31 D1：root 写 dev 属主日志被 fs.protected_regular 拒绝，先清旧文件
  # M30 历史债清理：与 M29 entrypoint 一致的多来源信任收集（逐个 --trusted-host，禁通配符）
  _ths=""; _th_add() { [ -n "$1" ] || return 0; case " $_ths " in *" $1 "*) ;; *) _ths="$_ths $1";; esac; }
  _th_add "$(printf '%s' "${DSH_PUBLIC_URL:-http://127.0.0.1:8080/dsh/}" | sed -E 's|^https?://([^/:]+).*|\1|')"
  for _ip in $(hostname -I 2>/dev/null); do _th_add "$_ip"; done
  _tsip=""; _tsip="$(ip -4 addr show tailscale0 2>/dev/null | grep -oE '100\.[0-9]+\.[0-9]+\.[0-9]+' | head -1)" || _tsip=""; _th_add "$_tsip"
  for _x in ${DEVBOX_EXTRA_TRUSTED_HOSTS:-}; do _th_add "$_x"; done
  _TH_ARGS=""; for _h in $_ths; do _TH_ARGS="$_TH_ARGS --trusted-host $_h"; done
  log "DSH 信任来源（升级重启）：$(echo $_ths | tr '\n' ' ')"
  (cd "$PROFILES_HOME" && PATH="$NODE_BIN_DIR:/usr/local/bin:/usr/bin:/bin" \
    DSH_PUBLIC_URL="${DSH_PUBLIC_URL:-http://127.0.0.1:8080/dsh/}" DEVBOX_EXTRA_TRUSTED_HOSTS="${DEVBOX_EXTRA_TRUSTED_HOSTS:-}" _TH_ARGS="$_TH_ARGS" \
    sh -c 'exec dsh web --host 127.0.0.1 --port 3081 --no-open --public-url "$DSH_PUBLIC_URL" $_TH_ARGS >>/tmp/dsh-web.log 2>&1' &) || warn "dsh 重启失败（查看 /tmp/dsh-web.log）"
fi
if [ "${MAGPIE_UPGRADED:-0}" = "1" ]; then
  PID="$(pgrep -f 'magpie web' | head -1)"; [ -n "$PID" ] && kill "$PID" 2>/dev/null && RESTART_NOTE="${RESTART_NOTE} magpie"
  rm -f /tmp/magpie-web.log  # M31 D1：同上
  _mweb="${MAGPIE_WEB_KEY:-}"; [ -z "$_mweb" ] && [ -s /var/lib/devbox/magpie-web-key ] && _mweb="$(cat /var/lib/devbox/magpie-web-key)"
  (cd "$PROFILES_HOME" && MAGPIE_WEB_KEY="$_mweb" MAGPIE_WEB_URL="${MAGPIE_WEB_URL:-http://127.0.0.1:8080/magpie/}" MAGPIE_TRUST_PROXY=1 \
    sh -c 'exec magpie web --addr 127.0.0.1:3430 --no-open --gateway >>/tmp/magpie-web.log 2>&1' &) || warn "magpie 重启失败（查看 /tmp/magpie-web.log）"
fi
[ -n "$RESTART_NOTE" ] && log "已重启服务:${RESTART_NOTE}（token 链接如有变化见 /run/devbox/dsh/url.txt）"
# TD-022/T1：升级/重启后刷新 SERVICES.md（DSH token/对外链接可能变化）
if [ -x /usr/local/share/devbox/tools/runtime/gen-services-md.sh ]; then
  /usr/local/share/devbox/tools/runtime/gen-services-md.sh && log "SERVICES.md 已刷新"
fi
log "升级流程结束"
