#!/usr/bin/env bash
# =============================================================================
# make-backup.sh —— 生成访问信息全量备份 deploy/backup-<日期>.yaml（M4 · 2026-12-10）
# 内容：域名/IP/端口/网段/各 Key/证书提示/用法示例 —— 使用服务所需全部信息
# 该文件含真实凭据：仅本地保存（.gitignore），是需求方了解如何访问服务的主入口
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
STATE=deploy/deploy-state.yaml
[ -f "$STATE" ] || { echo "缺少 $STATE" >&2; exit 1; }
v(){ grep -E "^[[:space:]]*$1:" "$STATE" | head -1 | sed -E "s/^[[:space:]]*$1:[[:space:]]*//; s/[\"']//g; s/[[:space:]]*#.*//"; }
OUT="deploy/backup-$(date +%Y%m%d).yaml"
HOST_IP=10.22.67.213; TS_IP=$(v ts_ipv4); [ -n "$TS_IP" ] || TS_IP=100.91.201.123
cat > "$OUT" <<EOF
# =============================================================================
# magpie-gw 访问信息全量备份（生成：$(date '+%F %T %z')，由 tools/make-backup.sh 维护）
# 用途：本文件即「如何访问 magpie-gw 服务」的唯一完整说明；含真实凭据，仅本地保存
# =============================================================================
meta:
  host: $(v host)
  generated: "$(date '+%F')"

# ── 访问地址（三选一）───────────────────────────────────────────────────────
access:
  lan:      https://${HOST_IP}:8000        # 本机/局域网（出网口 eno1，网段 10.22.67.0/24；自签证书，浏览器首次需信任）
  ts_ipv4:  https://${TS_IP}               # Tailscale IPv4
  ts_name:  https://magpie-ts              # Tailscale 域名（tailnet 内 MagicDNS）
  local:    https://127.0.0.1:8000         # 仅部署宿主机本机
  scheme: https-only                        # 全部入口仅 HTTPS（8000 站点亦为 https）
  cert: caddy-internal-ca                   # 自签（Caddy internal CA），首次访问浏览器信任一次

# ── 端口表 ─────────────────────────────────────────────────────────────────
ports:
  https_lan: 8000        # 宿主发布（全接口）→ Caddy → 面板/网关
  https_ts: 443          # TS netns 内 Caddy 直听，无需宿主发布
  gateway_raw: 3425      # OpenAI 兼容网关原始端口（仅 netns 内）
  panel_raw: 3430        # 面板原始端口（仅 netns 内）

# ── 凭据 ───────────────────────────────────────────────────────────────────
credentials:
  web_key: "$(v web_key)"            # 面板登录（浏览器访问任一地址后输入）
  gateway_key: "$(v gateway_key)"    # 模型调用 Bearer（/v1 接口）
  mcp_key: 见面板-设置-MCP            # MCP 凭据在面板录入管理（无独立静态 Key）
  providers: 见面板-供应商            # 模型供应商 Key（如 zhipu sk-…）面板录入
tailscale:
  node_name: magpie-ts
  authkey: tskey-auth-kyTEAZLfwG11CNTRL-3o9HJTGvYxCrbLnTXvj5xCgjEk5aMzbD
  ts_ipv4: ${TS_IP}

# ── 快速用法 ───────────────────────────────────────────────────────────────
usage:
  panel: "浏览器打开任一 access 地址 → 输入 web_key"
  models_list: "curl -sk -H 'Authorization: Bearer <gateway_key>' ${TS_IP:+https://${TS_IP}}/v1/models"
  chat: "curl -sk -X POST https://${HOST_IP}:8000/v1/chat/completions -H 'Authorization: Bearer <gateway_key>' -H 'Content-Type: application/json' -d '{\"model\":\"our-free-model/kilo-auto/free\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}'"
  pi_cli: "pi -p --provider magpie --model our-free-model/kilo-auto/free '...'（provider 配置见容器 ~/.pi/agent/models.json）"
  docs: 仓库 solutions/magpie-gw/docs/{access-and-keys,mcp-and-models,key-management}.md
EOF
chmod 600 "$OUT"
echo "已生成 $OUT"
