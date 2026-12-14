#!/usr/bin/env bash
# =============================================================================
# make-backup.sh —— 访问信息全量备份（v5 · 服务清单式+deploy 段；v20-P3 方案一 + v20-P4② token 公共化，标注与 :135 生成横幅一致）
# 结构（用户批示）：备份文件 = 自动生成（meta）+ 手工维护（access/services 条目/
#   credentials）+ 动态生成（每条目 url_* 三入口由本脚本 for 循环从 access × path 拼接）
# 变更：v3 起生成后直接推送备份仓 zeek-zhao/backup → magpie-gw/<主机短名>-<YYYYMMDD-HHmm>.yaml
#       仅临时写 /tmp 中转，推送成功后删除（本地留 backup-latest-local.yaml 同内容镜像）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/../.."
# v20-P2 一份化：唯一配置源=软链入口 deploy/config.yaml（MAGPIE_GW_STATE 保留兼容 bats/CI fixture 指向）
kit_autowire 2>/dev/null || true   # v20-P4.2i：裸跑自适配（验收 D5）
CONF="${MAGPIE_GW_WORK:+$MAGPIE_GW_WORK/}config.yaml"
[ -f "$CONF" ] || CONF="${MAGPIE_GW_STATE:-deploy/config.yaml}"
[ -f "$CONF" ] || { echo "缺少 $CONF（唯一配置源）。两种来源任选其一：" >&2; echo "  A) 备份数据：bash tools/ops/fetch-config.sh" >&2; echo "  B) 全新生成：kit install（或 bash tools/ops/fetch-config.sh --file <本地yaml>）" >&2; exit 1; }
v(){ # <段.键|平铺键> → 值。段.键=顶层段内键行（fixture/快照分段结构）；解析空回退平铺行匹配（兼容旧平铺快照）
  local out=""
  case "$1" in
    *.*)
      out=$(awk -v p="$1" '
        BEGIN{i=index(p,".");seg=substr(p,1,i-1);key=substr(p,i+1)}
        /^[[:space:]]*#/ {next}
        $0 ~ "^"seg"[[:space:]]*:" {f=1;next}
        /^[^[:space:]]/ {f=0}
        f && $0 ~ "^[[:space:]]+"key"[[:space:]]*:" {sub("^[[:space:]]+"key"[[:space:]]*:[[:space:]]*","");print;exit}
      ' "$CONF")
      ;;
  esac
  [ -n "$out" ] || out=$(grep -E "^[[:space:]]*$1:" "$CONF" | head -1 | sed -E "s/^[[:space:]]*$1:[[:space:]]*//")
  printf '%s' "$out" | sed -E 's/["'\'']//g; s/[[:space:]]*#.*//'
}
# help 密码（v20-P2 · /help Basic 门唯一来源）：优先现用密码（help-password.local）→ 旧快照 → 新生成；
# 骨架 credentials.help_password 非空时以其为准（轮换入口：改骨架→清空 help-password.local→跑本脚本）
_help_password(){
  local sp; sp=$(v credentials.help_password 2>/dev/null || true)
  case "$sp" in 见*) sp="" ;; esac
  if [ -n "$sp" ]; then rm -f "${MAGPIE_GW_LOCALDIR:-deploy}/help-password.local"; echo "$sp"; return; fi
  if [ -f "${MAGPIE_GW_LOCALDIR:-deploy}/help-password.local" ]; then local cur; cur=$(tr -d "[:space:]" < "${MAGPIE_GW_LOCALDIR:-deploy}/help-password.local"); [ -n "$cur" ] && { echo "$cur"; return; }; fi
  local latest prev lp
  latest=$(ls -1 "${MAGPIE_GW_LOCALDIR:-deploy}/config.yaml" "${MAGPIE_GW_LOCALDIR:-deploy}/backup-latest-local.yaml" 2>/dev/null | head -1 || true)
  if [ -n "$latest" ] && [ -f "$latest" ]; then
    prev=$(awk '/^credentials:/{f=1;next} /^[^[:space:]]/{f=0} f&&/^[[:space:]]+help_password:/{sub(/^.*help_password:[[:space:]]*"?/,"");sub(/".*$/,"");print;exit}' "$latest")
    [ -n "$prev" ] && { echo "$prev"; return; }
  fi
  lp=$(openssl rand -hex 8 2>/dev/null || (cat /proc/sys/kernel/random/uuid | tr -d '-' | cut -c1-16))
  mkdir -p "${MAGPIE_GW_LOCALDIR:-deploy}"; printf '%s\n' "$lp" > "${MAGPIE_GW_LOCALDIR:-deploy}/help-password.local"; chmod 600 "${MAGPIE_GW_LOCALDIR:-deploy}/help-password.local" 2>/dev/null || true
  echo "$lp"
}
cred(){ # <name> → credentials.<name> 值（骨架唯一凭证源；骨架空时按名回落运行态来源）
  local val; val=$(v "credentials.$1" 2>/dev/null || true)
  if [ -z "$val" ] && [ "$1" = "help_password" ]; then val=$(_help_password); fi
  printf '%s' "$val"
}
BACKUP_REPO="${BACKUP_REPO:-zeek-zhao/backup}"; BACKUP_BRANCH="${BACKUP_BRANCH:-main}"; BACKUP_DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-magpie-gw}"
# 2026-12-12 批示：token 与推送逻辑公共化 → common/backup-lib.sh（本文件只做快照渲染）
GH_TOKEN_FILE="${GH_TOKEN_FILE:-$HOME/.config/magpie-gw/backup.token}"
# shellcheck disable=SC1091
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_LIB=""
for _c in "$SCRIPT_DIR/../../../common/backup-lib.sh" "$SCRIPT_DIR/../../../../common/backup-lib.sh" /kit/common/backup-lib.sh; do
  [ -f "$_c" ] && _LIB="$_c" && break
done
[ -n "$_LIB" ] || { echo "[FATAL] backup-lib.sh 未找到" >&2; exit 1; }
# shellcheck disable=SC1090
source "$_LIB"
type bk_token >/dev/null 2>&1 || { echo "[FATAL] backup-lib.sh 加载异常" >&2; exit 1; }
TOKEN="$(bk_token)"
[ -n "$TOKEN" ] || { echo "缺少备份仓 token（GH_TOKEN / GITHUB_TOKEN / config.yaml deploy.gh_token / deploy/gw-deploy.env / $GH_TOKEN_FILE）" >&2; exit 1; }

HOST_S="$(hostname -s)"; STAMP="$(date +%Y%m%d-%H%M)"
OUT="/tmp/magpie-gw-backup-${HOST_S}-${STAMP}.yaml"
trap 'rm -f "$OUT"' EXIT

# ── 现网事实探测（动态生成层的输入）──────────────────────────────────────────
# 主机出网 IP（用户口径）：config lan_ip 手工值优先 → 默认路由源地址（能访问外网的地址）→ hostname -I 兜底
HOST_IP="$(v meta.lan_ip 2>/dev/null || true)"
[ -n "$HOST_IP" ] && [ "$HOST_IP" != "auto" ] || HOST_IP=$(ip route get 1.1.1.1 2>/dev/null | grep -oE 'src [0-9.]+' | awk '{print $2}')
[ -n "$HOST_IP" ] || HOST_IP=$(hostname -I 2>/dev/null | awk '{print $1}')
WEB_PORT="$(v meta.web_port 2>/dev/null || echo 8000)"
TS_NAME=$(v tailscale.node_name 2>/dev/null || true); [ -n "$TS_NAME" ] || TS_NAME=magpie-ts
TS_IP=$(v tailscale.ts_ipv4 2>/dev/null || true)
TS_IP="${TS_IP#https://}"; TS_IP="${TS_IP#http://}"
TS_CT="$(docker ps --format '{{.Names}}' | grep -E 'magpie.*ts|ts.*magpie' | head -1)"
TS_JSON="$(docker exec "${TS_CT:-magpie-gw-ts}" tailscale status --json 2>/dev/null || true)"
TS_FQDN="$(printf '%s' "$TS_JSON" | python3 -c "import json,sys;d=json.load(sys.stdin);print((d.get('Self',{}).get('DNSName') or '').rstrip('.') or '')" 2>/dev/null || true)"
[ -z "$TS_FQDN" ] && { TS_FQDN="$TS_NAME"; echo "[WARN] 无法探测 MagicDNS FQDN，ts_name 回落节点名 $TS_NAME"; }
if [ -z "$TS_IP" ] || [ "$TS_IP" = "auto" ]; then
  TS_IP="$(printf '%s' "$TS_JSON" | python3 -c "import json,sys;d=json.load(sys.stdin);print((d.get('Self',{}).get('TailscaleIPs') or [''])[0] or '')" 2>/dev/null || true)"
  [ -z "$TS_IP" ] && TS_IP=$(v tailscale.ts_ipv4 2>/dev/null || true)
fi
WEB_KEY="$(cred web_key)"; GK_U="$(cred gateway_key_usage)"
# v20-P3③：空凭据拒绝渲染（曾致 213 唯一源被空快照污染）
[ -n "$WEB_KEY" ] && [ -n "$GK_U" ] || { echo "[FATAL] 唯一源缺 web_key/gateway_key_usage（拒绝生成空凭据快照）——先 bash deploy/deploy-up.sh 刷新 deploy/config.yaml，或核对软链指向" >&2; exit 1; }

# ── services 条目解析 + for 循环渲染（动态生成层）────────────────────────────
# 条目字段提取（awk 单遍切条目）：id/desc/path/raw_port/container/docker/test + credentials refs
SVCS_RAW="$(awk '
  /^services:/{f=1;next} /^[^ #]/{f=0} f' "$CONF")"
N="$(printf '%s' "$SVCS_RAW" | grep -c '^  - id:' || true)"
render_services(){ # 输出 services: yaml 段（含 url_* 渲染）
  local idx=0
  while [ "$idx" -lt "$N" ]; do
    idx=$((idx+1))
    awk -v want="$idx" -v n="$idx" '
      BEGIN{f=0;c=0}
      /^  - id:/{c++; if(c==want)f=1; else if(f&&c>want)exit}
      f' <<<"$SVCS_RAW" > "/tmp/svc-$$.txt"
    local sid sdesc spath sport scont sdock stest
    sid=$(grep -oE '^  - id:.*' "/tmp/svc-$$.txt" | head -1 | sed -E 's/^  - id:[[:space:]]*//; s/["]//g')
    sdesc=$(awk -F'desc:' '/desc:/{print $2; exit}' "/tmp/svc-$$.txt" | sed -E 's/^[[:space:]]*//; s/[[:space:]]*$//; s/^"//; s/"$//')
    spath=$(awk -F'path:' '/path:/{print $2; exit}' "/tmp/svc-$$.txt" | sed -E 's/^[[:space:]]*//; s/[[:space:]]*$//; s/^"//; s/"$//')
    sport=$(awk -F'raw_port:' '/raw_port:/{print $2; exit}' "/tmp/svc-$$.txt" | sed -E 's/^[[:space:]]*//')
    scont=$(awk -F'container:' '/^[[:space:]]+container:/{print $2; exit}' "/tmp/svc-$$.txt" | sed -E 's/^[[:space:]]*//; s/^"//; s/"$//')
    sdock=$(awk -F'docker:' '/docker:/{print $2; exit}' "/tmp/svc-$$.txt" | sed -E 's/^[[:space:]]*//; s/^"//; s/"$//')
    stest=$(awk -F'test:' '/test:/{print $2; exit}' "/tmp/svc-$$.txt" | sed -E 's/^[[:space:]]*//; s/^"//; s/"$//')
    # {cred} 引用替换（path 内 {web_key} 等；pat 引号化避免 ${} 展开吞花括号）
    local ref pat val; while read -r ref; do
      [ -n "$ref" ] || continue
      val="$(cred "$ref")"
      pat="{${ref}}"
      spath="${spath//"$pat"/$val}"
    done < <(grep -oE '\{[a-z_]+\}' <<<"$spath" | tr -d '{}' | sort -u)
    echo "  - id: ${sid}"
    echo "    desc: \"${sdesc}\""
    if [ "$spath" != "-" ]; then
      local p1="$spath"; case "$spath" in /*) ;; *) p1="/$spath";; esac
      echo "    url_ts_name: \"https://${TS_NAME}${p1}\""
      echo "    url_ts_ipv4: \"https://${TS_IP}${p1}\""
      echo "    url_lan:     \"https://${HOST_IP}:${WEB_PORT}${p1}\""
    fi
    [ "$sport" = "-" ] || echo "    raw_port: ${sport}"
    [ "$scont" = "-" ] || echo "    container: ${scont}"
    echo "    docker: \"${sdock}\""
    echo "    credentials:"
    grep -oE '\{name: [^}]+\}' "/tmp/svc-$$.txt" | while read -r pair; do
      local cn cref cwhere
      cn=$(sed -E 's/\{name: ([^,]+),.*/\1/' <<<"$pair")
      cref=$(sed -E 's/.*, ref: ([^,]+),.*/\1/' <<<"$pair")
      cwhere=$(sed -E 's/.*, where: "//; s/"\}$//' <<<"$pair")
      local sec="${cref#credentials.}"; sec="${sec:-$cn}"
      echo "      - ${cn}: \"$(cred "$sec")\"   # ${cwhere}"
    done
    echo "    test: \"${stest}\""
    rm -f "/tmp/svc-$$.txt"
  done
}

cat > "$OUT" <<EOF
# =============================================================================
# magpie-gw 访问信息全量备份（生成：$(date '+%F %T %z')，tools/ops/make-backup.sh v5 服务清单式+deploy 段）
# 结构：自动生成（meta）+ 手工维护（access/services 配置项/credentials）+ 动态生成（url_* 三入口拼接）
# 用途：本文件即「如何访问 magpie-gw 服务」的唯一完整说明；含真实凭据，备份仓须私有
# =============================================================================
meta:
  host: ${HOST_S}
  generated: "$(date '+%F')"
  generator: make-backup.sh v5
  lan_ip: ${HOST_IP}       # 部署端 Caddyfile 渲染输入
  web_port: ${WEB_PORT}    # 部署端宿主发布端口

# ── 访问原料（地址拼接输入；主访问口径：TS IPv4）────────────────────────────
access:
  ts_ipv4:  https://${TS_IP}               # Tailscale IPv4（主）
  ts_name:  https://${TS_NAME}             # Tailscale 短域名（MagicDNS 短名；tailnet 内解析）
  lan:      https://${HOST_IP}:${WEB_PORT} # 局域网共享（网段 10.22.67.0/24；自签证书首次需信任；**当前宿主防火墙未对外放行 8000，外部主机不可达，仅宿主本机可用——如需局域网共享请运维放行**）
  scheme: https-only                        # 全部入口仅 HTTPS
  cert: caddy-internal-ca                   # 自签（Caddy internal CA），首次访问浏览器信任一次

# ── 服务清单（每服务一条目；url_* 为动态生成，配置项/凭证/测试方法为手工维护）──
services:
$(render_services)

# ── 端口表 ─────────────────────────────────────────────────────────────────
ports:
  https_lan: ${WEB_PORT}   # 宿主发布（全接口）→ Caddy → 面板/网关/MCP
  https_ts: 443            # TS netns 内 Caddy 直听，无需宿主发布
  gateway_raw: 3425        # OpenAI 兼容网关 / MCP 端点原始端口（仅 netns 内）
  panel_raw: 3430          # 面板原始端口（仅 netns 内）

# ── 凭据（唯一凭证源；条目内 credentials 与此处一致）────────────────────────
credentials:
  web_key: "${WEB_KEY}"                         # 面板登录（?k= 已拼入 panel urls）
  gateway_key_deploy: "$(cred gateway_key_deploy)"
  gateway_key_usage: "${GK_U}"                  # 主 Key（远端 DSH MAGPIE_GATEWAY_KEY 同此值）
  gateway_key_dev: "$(cred gateway_key_dev)"
  help_user: "$(cred help_user)"                # /help Basic 账号（v20-P3 方案二：进唯一源）
  help_password: "$(_help_password)"            # /help Basic 密码（v20-P2；唯一来源=本字段）
  mcp_key: 见面板-设置-MCP
  providers: 见面板-供应商
tailscale:
  node_name: ${TS_NAME}
  ts_ipv4: ${TS_IP}

# ── 部署参数（v20-P2 配置一份化：快照即完整部署配置；敏感项凭备份仓私有性保护）──
deploy:
  gh_token: "$(v deploy.gh_token 2>/dev/null || true)"        # v20-P4②：GitHub PAT 随快照走（换机恢复免 env）
  authkey: "$(v deploy.authkey 2>/dev/null || true)"          # TS 节点预授权 key（tskey-auth-…，可空）
  ts_api_key: "$(v deploy.ts_api_key 2>/dev/null || true)"    # TS Admin API key（固定名保障）
  http_proxy: "$(v deploy.http_proxy 2>/dev/null || true)"
  https_proxy: "$(v deploy.https_proxy 2>/dev/null || true)"
  images:
    magpie: "$(v deploy.images.magpie 2>/dev/null || true)"
    caddy: "$(v deploy.images.caddy 2>/dev/null || true)"
    npm_registry: "$(v deploy.images.npm_registry 2>/dev/null || true)"
  magpie:
    providers: "$(v deploy.magpie.providers 2>/dev/null || true)"
    console: "$(v deploy.magpie.console 2>/dev/null || true)"
    redact: "$(v deploy.magpie.redact 2>/dev/null || true)"

# ── 快速用法 ───────────────────────────────────────────────────────────────
usage:
  panel_full: "https://${TS_IP}/?k=${WEB_KEY}（完整可点击面板 URL，key 已拼接）"
  panel_lan:  "https://${HOST_IP}:${WEB_PORT}/?k=${WEB_KEY}（局域网完整面板 URL，复查⑤）"
  panel_ts:   "https://${TS_NAME}/?k=${WEB_KEY}（TS 短域名完整面板 URL，复查⑤）"
  help_login: "$(cred help_user 2>/dev/null || echo help):$(cred help_password 2>/dev/null || echo '<help_password>')（/help 登录对，复查⑥）"
  panel: "浏览器打开任一 access 地址 → 输入 web_key；个人页 /me；插件用量 /?view=plugin-usage"
  mcp_hub: "https://${TS_IP}/mcp/magpie/hub（可加 ?tools=on-demand；Bearer 用任一网关 Key）"
  models_list: "curl -sk -H 'Authorization: Bearer <gateway_key>' https://${TS_IP}/v1/models"
  chat: "curl -sk -X POST https://${TS_IP}/v1/chat/completions -H 'Authorization: Bearer <gateway_key>' -H 'Content-Type: application/json' -d '{\"model\":\"our-free-model/kilo-auto/free\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}'"
  help_page: "curl -sk -u '$(cred help_user):<help_password>' https://${TS_IP}/help/"
  pi_cli: "pi -p --provider magpie --model our-free-model/kilo-auto/free '...'（provider 配置见容器 ~/.pi/agent/models.json）"
  docs: 仓库 solutions/magpie-gw/docs/{access-and-keys,mcp-and-models,key-management}.md
EOF
chmod 600 "$OUT"
rm -f "/tmp/svc-$$.txt"

# ── 推送备份仓（Contents API，PUT = 幂等覆盖同名文件；DRY_RUN=1 跳过推送仅落本地）──
if [ "${DRY_RUN:-0}" = "1" ]; then
  echo "[DRY_RUN] 跳过推送；渲染结果见 deploy/backup-latest-local.yaml（服务清单 ${N} 条）"
else
bk_push_file "${BACKUP_REPO}" "${BACKUP_BRANCH}" "${BACKUP_DIR_IN_REPO}/${HOST_S}-${STAMP}.yaml" "$OUT" \
  "backup(magpie-gw): ${HOST_S} ${STAMP}（v5 服务清单式+deploy 段）" >/dev/null \
  && echo "已推送备份：${BACKUP_REPO} → ${BACKUP_DIR_IN_REPO}/${HOST_S}-${STAMP}.yaml（branch ${BACKUP_BRANCH}）"
fi

# 本地副本（v20-P2）：deploy-up 渲染 HELP_HASH 的回落读取源（唯一源仍是备份仓，此为同内容本地镜像）
mkdir -p "${MAGPIE_GW_LOCALDIR:-deploy}" && cp "$OUT" "${MAGPIE_GW_LOCALDIR:-deploy}/backup-latest-local.yaml" && chmod 600 "${MAGPIE_GW_LOCALDIR:-deploy}/backup-latest-local.yaml"
# 同步 help_password 到 deploy/config.yaml（v20-P2 一份化：本地入口跟随软链写实际文件）
if [ -f deploy/config.yaml ]; then
  HP_NEW="$(grep -E '^[[:space:]]+help_password:' deploy/backup-latest-local.yaml | head -1 | sed -E 's/^.*help_password:[[:space:]]*"?//; s/".*$//')"
  HP_CUR="$(grep -E '^[[:space:]]+help_password:' deploy/config.yaml | head -1 | sed -E 's/^.*help_password:[[:space:]]*"?//; s/".*$//')"
  if [ -n "${HP_NEW:-}" ] && [ -z "${HP_CUR:-}" ]; then
    awk -v hp="  help_password: \"$HP_NEW\"" '/^credentials:/{print; print hp; next} /^  mcp_key:/&&done!=1{print; done=1; next} {print}' \
      deploy/config.yaml > deploy/config.yaml.tmp \
      && mv deploy/config.yaml.tmp deploy/config.yaml \
      && echo "已同步 help_password → deploy/config.yaml"
  fi
fi
echo "本地副本：${MAGPIE_GW_LOCALDIR:-deploy}/backup-latest-local.yaml（服务清单 ${N} 条）"
