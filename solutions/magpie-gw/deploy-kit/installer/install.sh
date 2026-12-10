#!/usr/bin/env bash
# =============================================================================
# install.sh —— magpie-gw 交互式一键部署（v3 · 2026-12-10 批示）
# 流程：动态交互配置 → 生成 deploy-state.yaml（真实）与 deploy-state.yaml.example（样例）→ 启动服务
# 运行环境：magpie-gw-deploy-kit 镜像内（挂载 docker.sock 与目标目录 /work）
# =============================================================================
set -euo pipefail
KIT=/kit; WORK=${WORK_DIR:-/work}
[ -d "$KIT" ] || KIT="$(dirname "$0")/.."
mkdir -p "$WORK"

ask(){ # ask <提示> <默认值> → 输出结果
  local p="$1" d="${2:-}" a
  read -r -p "$p${d:+ [$d]}: " a; echo "${a:-$d}"
}
genkey(){ local pfx="$1"; echo "${pfx}-$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)"; }

echo "==== magpie-gw 交互式部署 ===="
TS_AUTHKEY=$(ask "Tailscale 预授权密钥 authkey" "")
[ -n "$TS_AUTHKEY" ] || { echo "[FATAL] authkey 必填" >&2; exit 1; }
WEB_KEY=$(ask "面板登录 web_key（回车=自动生成）" "$(genkey web)")
GK_DEPLOY=$(ask "网关 Key·部署测试（回车=自动生成 deploy-）" "$(genkey deploy)")
GK_USAGE=$(ask "网关 Key·正常使用主 Key（回车=自动生成 usage-）" "$(genkey usage)")
GK_DEV=$(ask "网关 Key·开发（回车=自动生成 dev-）" "$(genkey dev)")
LAN_IP=$(ask "局域网入口 IP（LAN :8000 发布地址）" "$(ip -4 addr show scope global 2>/dev/null | grep -oE 'inet [0-9.]+' | head -1 | cut -d' ' -f2)")
TS_HOSTNAME=$(ask "Tailscale 节点名" "magpie-ts")
MAGPIE_VER=$(ask "magpie 镜像 tag（stable=最新稳定版）" "stable")
PROXY=$(ask "HTTP 代理（可选，回车跳过）" "")

# ── 生成真实 deploy-state.yaml ──
STAMP="$(date '+%F')"
cat > "$WORK/deploy-state.yaml" <<YEOF
meta:
  host: "$(hostname -s)"
  updated: "${STAMP}"
tailscale:
  node_name: ${TS_HOSTNAME}
  authkey: "${TS_AUTHKEY}"
  ts_ipv4: ""
magpie:
  channel: stable
  gateway_key_deploy: "${GK_DEPLOY}"
  gateway_key_usage: "${GK_USAGE}"
  gateway_key_dev: "${GK_DEV}"
  web_key: "${WEB_KEY}"
  redact: "1"
  providers: ""
images:
  magpie_image: "ghcr.io/zeek-zhao/magpie:${MAGPIE_VER}"
YEOF
[ -n "$PROXY" ] && printf '  http_proxy: "%s"\n  https_proxy: "%s"\n' "$PROXY" "$PROXY" >> "$WORK/deploy-state.yaml"

# ── 生成样例配置（占位符化）──
sed -e "s|authkey: .*|authkey: \"tskey-auth-xxxx\"|" \
    -e "s|gateway_key_deploy: .*|gateway_key_deploy: \"deploy-xxxx\"|" \
    -e "s|gateway_key_usage: .*|gateway_key_usage: \"usage-xxxx\"|" \
    -e "s|gateway_key_dev: .*|gateway_key_dev: \"dev-xxxx\"|" \
    -e "s|web_key: .*|web_key: \"web-xxxx\"|" \
    "$WORK/deploy-state.yaml" > "$WORK/deploy-state.yaml.example"

# ── 落位部署物料并启动 ──
mkdir -p "$WORK/deploy" "$WORK/caddy" "$WORK/tools"
cp "$KIT/deploy/deploy-up.sh" "$WORK/deploy/"
cp "$KIT/docker-compose.yml" "$WORK/"
cp "$KIT/caddy/Caddyfile" "$WORK/caddy/"
cp "$KIT/tools/make-backup.sh" "$WORK/tools/" 2>/dev/null || true
chmod +x "$WORK/deploy/deploy-up.sh" "$WORK/tools/make-backup.sh" 2>/dev/null || true
cd "$WORK"
echo "==== 配置完成，启动服务 ===="
./deploy/deploy-up.sh up -d
sleep 6
docker exec magpie-gw-ts tailscale ip -4 2>/dev/null | head -1 | { read TSIP; [ -n "$TSIP" ] && sed -i "s|ts_ipv4: \"\"|ts_ipv4: \"${TSIP}\"|" "$WORK/deploy-state.yaml" && echo "TS IPv4: ${TSIP}（已回填）"; } || true
echo "==== 部署完成 ===="
echo "访问：https://${TS_HOSTNAME} / https://<TS_IP> / https://${LAN_IP}:8000（自签证书需信任一次）"
echo "面板登录：web_key（见 $WORK/deploy-state.yaml）；备份：tools/make-backup.sh 直推备份仓"
