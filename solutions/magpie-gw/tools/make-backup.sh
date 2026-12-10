#!/usr/bin/env bash
# =============================================================================
# make-backup.sh —— 访问信息全量备份（v3 · 2026-12-10 批示）
# 变更：不再落本地长期保存；生成后直接推送到备份仓库
#       https://github.com/zeek-zhao/backup → magpie-gw/<主机短名>-<YYYYMMDD-HHmm>.yaml
# 内容：域名/IP/端口/网段/三把网关 Key/web_key/TS authkey/用法示例
# 仅临时写 /tmp 中转，推送成功后删除（本地不留痕）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
STATE=deploy/deploy-state.yaml
[ -f "$STATE" ] || { echo "缺少 $STATE" >&2; exit 1; }
v(){ grep -E "^[[:space:]]*$1:" "$STATE" | head -1 | sed -E "s/^[[:space:]]*$1:[[:space:]]*//; s/[\"']//g; s/[[:space:]]*#.*//"; }
BACKUP_REPO="${BACKUP_REPO:-$(v repo 2>/dev/null || true)}"; BACKUP_REPO="${BACKUP_REPO:-zeek-zhao/backup}"
BACKUP_BRANCH="${BACKUP_BRANCH:-$(v branch 2>/dev/null || true)}"; BACKUP_BRANCH="${BACKUP_BRANCH:-main}"
BACKUP_DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-$(v dir 2>/dev/null || true)}"; BACKUP_DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-magpie-gw}"
GH_TOKEN_FILE="${GH_TOKEN_FILE:-$HOME/.config/magpie-gw/backup.token}"   # PAT（repo 权限），仅本地
# token 解析顺序（2026-12-10 批示②）：环境变量 GH_TOKEN/GITHUB_TOKEN → 部署 state deploy/backup.env → token 文件 → 交互输入
if [ -n "${GH_TOKEN:-}" ]; then TOKEN="$GH_TOKEN";
elif [ -n "${GITHUB_TOKEN:-}" ]; then TOKEN="$GITHUB_TOKEN";
elif [ -f "$(dirname "$0")/../deploy/backup.env" ]; then TOKEN="$(grep -E '^GH_TOKEN=' "$(dirname "$0")/../deploy/backup.env" | cut -d= -f2-)";
elif [ -f "$GH_TOKEN_FILE" ]; then TOKEN="$(cat "$GH_TOKEN_FILE")";
else read -r -p "备份仓 gh token（PAT·repo 权限）: " TOKEN; fi
[ -n "$TOKEN" ] || { echo "缺少备份仓 token（GH_TOKEN 环境变量 / deploy/backup.env / $GH_TOKEN_FILE）" >&2; exit 1; }

HOST_S="$(hostname -s)"
STAMP="$(date +%Y%m%d-%H%M)"
OUT="/tmp/magpie-gw-backup-${HOST_S}-${STAMP}.yaml"
trap 'rm -f "$OUT"' EXIT

HOST_IP="$(v lan_ip 2>/dev/null || true)"; [ -n "$HOST_IP" ] || HOST_IP=$(hostname -I 2>/dev/null | awk '{print $1}')
TS_IP=$(v ts_ipv4); TS_NAME=$(v node_name); [ -n "$TS_NAME" ] || TS_NAME=magpie-ts
cat > "$OUT" <<EOF
# =============================================================================
# magpie-gw 访问信息全量备份（生成：$(date '+%F %T %z')，由 tools/make-backup.sh 推送）
# 用途：本文件即「如何访问 magpie-gw 服务」的唯一完整说明；含真实凭据，备份仓须私有
# =============================================================================
meta:
  host: ${HOST_S}
  generated: "$(date '+%F')"

# ── 访问地址（主访问口径：TS IPv4）────────────────────────────────────────
access:
  ts_ipv4:  https://${TS_IP}               # Tailscale IPv4（主）
  ts_name:  https://${TS_NAME}             # Tailscale 域名（tailnet 内 MagicDNS）
  lan:      https://${HOST_IP}:8000        # 局域网共享（网段 10.22.67.0/24；自签证书，浏览器首次需信任）
  scheme: https-only                        # 全部入口仅 HTTPS
  cert: caddy-internal-ca                   # 自签（Caddy internal CA），首次访问浏览器信任一次

# ── 服务链接（v5 批示④：完整可点击 URL，直接复制粘贴使用）───────────────────
services:
  panel_ts_domain: "https://${TS_NAME}/?k=$(v web_key)"
  panel_ts_ipv4:   "https://${TS_IP}/?k=$(v web_key)"
  panel_lan:       "https://${HOST_IP}:8000/?k=$(v web_key)"
  gateway_v1:      "https://${TS_IP}/v1（OpenAI 兼容；Authorization: Bearer $(v gateway_key_usage)）"
  mcp_hub:         "https://${TS_IP}/mcp/magpie/hub（Bearer $(v gateway_key_usage)；可加 ?tools=on-demand）"
  help_page:       "https://${TS_IP}/help"
  pi_cli:          "pi -p --provider magpie --model our-free-model/kilo-auto/free '...'"

# ── 端口表 ─────────────────────────────────────────────────────────────────
ports:
  https_lan: 8000        # 宿主发布（全接口）→ Caddy → 面板/网关/MCP
  https_ts: 443          # TS netns 内 Caddy 直听，无需宿主发布
  gateway_raw: 3425      # OpenAI 兼容网关 / MCP 端点原始端口（仅 netns 内）
  panel_raw: 3430        # 面板原始端口（仅 netns 内）

# ── 凭据（三把网关 Key 场景分离：deploy=部署测试 usage=正常使用 dev=开发）──
credentials:
  web_key: "$(v web_key)"                  # 面板登录（浏览器访问任一地址后输入）
  gateway_key_deploy: "$(v gateway_key_deploy)"
  gateway_key_usage: "$(v gateway_key_usage)"   # 主 Key（远端 DSH MAGPIE_GATEWAY_KEY 同此值）
  gateway_key_dev: "$(v gateway_key_dev)"
  mcp_key: 见面板-设置-MCP            # MCP 凭据在面板录入管理（无独立静态 Key）
  providers: 见面板-供应商            # 模型供应商 Key（如 zhipu sk-…）面板录入
tailscale:
  node_name: ${TS_NAME}
  ts_ipv4: ${TS_IP}

# ── 快速用法 ───────────────────────────────────────────────────────────────
usage:
  panel_full: "https://${TS_IP}/?k=$(v web_key)（完整可点击面板 URL，key 已拼接）"
  panel: "浏览器打开任一 access 地址 → 输入 web_key；个人页 /me；插件用量 /?view=plugin-usage"
  mcp_hub: "https://${TS_IP}/mcp/magpie/hub（可加 ?tools=on-demand；Bearer 用任一网关 Key）"
  models_list: "curl -sk -H 'Authorization: Bearer <gateway_key>' https://${TS_IP}/v1/models"
  chat: "curl -sk -X POST https://${TS_IP}/v1/chat/completions -H 'Authorization: Bearer <gateway_key>' -H 'Content-Type: application/json' -d '{\"model\":\"our-free-model/kilo-auto/free\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}'"
  pi_cli: "pi -p --provider magpie --model our-free-model/kilo-auto/free '...'（provider 配置见容器 ~/.pi/agent/models.json）"
  docs: 仓库 solutions/magpie-gw/docs/{access-and-keys,mcp-and-models,key-management}.md
EOF
chmod 600 "$OUT"

# ── 推送备份仓（Contents API，PUT = 幂等覆盖同名文件）───────────────────────
REPO_JSON="$(curl -fsSL -H "Authorization: Bearer ${TOKEN}" "https://api.github.com/repos/${BACKUP_REPO}")"
BRANCH_SHA="$(curl -fsSL -H "Authorization: Bearer ${TOKEN}" "https://api.github.com/repos/${BACKUP_REPO}/branches/${BACKUP_BRANCH}" | python3 -c "import json,sys;print(json.load(sys.stdin)['commit']['sha'])")"
B64="$(base64 -w0 "$OUT")"
BLOB="$(curl -fsSL -X POST -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" \
  -d "{\"content\":\"${B64}\",\"encoding\":\"base64\"}" "https://api.github.com/repos/${BACKUP_REPO}/git/blobs" | python3 -c "import json,sys;print(json.load(sys.stdin)['sha'])")"
CUR_SHA="$(curl -fsSL -H "Authorization: Bearer ${TOKEN}" "https://api.github.com/repos/${BACKUP_REPO}/contents/${BACKUP_DIR_IN_REPO}/${HOST_S}-${STAMP}.yaml?ref=${BACKUP_BRANCH}" 2>/dev/null | grep -oE '"sha": *"[0-9a-f]{40}"' | head -1 | cut -d'"' -f4 || true)"
TREE="$(curl -fsSL -X POST -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" \
  -d "{\"base_tree\":\"${BRANCH_SHA}\",\"tree\":[{\"path\":\"${BACKUP_DIR_IN_REPO}/${HOST_S}-${STAMP}.yaml\",\"mode\":\"100644\",\"type\":\"blob\",\"sha\":\"${BLOB}\"}]}" \
  "https://api.github.com/repos/${BACKUP_REPO}/git/trees" | python3 -c "import json,sys;print(json.load(sys.stdin)['sha'])")"
COMMIT="$(curl -fsSL -X POST -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" \
  -d "{\"message\":\"backup(magpie-gw): ${HOST_S} ${STAMP}\",\"tree\":\"${TREE}\",\"parents\":[\"${BRANCH_SHA}\"]}" \
  "https://api.github.com/repos/${BACKUP_REPO}/git/commits" | python3 -c "import json,sys;print(json.load(sys.stdin)['sha'])")"
curl -fsSL -X PATCH -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" \
  -d "{\"sha\":\"${COMMIT}\"}" "https://api.github.com/repos/${BACKUP_REPO}/git/refs/heads/${BACKUP_BRANCH}" >/dev/null
echo "已推送备份：${BACKUP_REPO} → ${BACKUP_DIR_IN_REPO}/${HOST_S}-${STAMP}.yaml（branch ${BACKUP_BRANCH}）"
