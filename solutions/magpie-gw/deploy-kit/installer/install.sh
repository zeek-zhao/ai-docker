#!/usr/bin/env bash
# =============================================================================
# install.sh —— magpie-gw 交互式一键部署（v4 · 2026-12-10 批示）
# 变更：
#   - 支持环境变量预置实现非交互部署（TS_AUTHKEY/WEB_KEY/GK_DEPLOY/GK_USAGE/
#     GK_DEV/LAN_IP/TS_HOSTNAME/MAGPIE_VER/PROXY/BACKUP_TOKEN 均可外部注入）
#   - 备份仓集成：默认 zeek-zhao/backup → magpie-gw/；
#     gh token 解析顺序：环境变量 GH_TOKEN → GITHUB_TOKEN → 已有 token 文件 → 交互输入；
#     写入 deploy/backup.env（chmod 600，仅本地），并注入 magpie 容器 GH_TOKEN
#   - 部署完成输出「拼接好的完整可点击面板 URL」（key 直接拼在 URL 上）
# 运行环境：magpie-gw-deploy-kit 镜像内（挂载 docker.sock 与目标目录 /work）
# =============================================================================
set -euo pipefail
KIT=/kit; WORK=${WORK_DIR:-/work}
[ -d "$KIT" ] || KIT="$(dirname "$0")/.."
mkdir -p "$WORK"

ask(){ # ask <提示> <默认值> → 输出结果（v5 批示⑥：非交互安全——stdin 关闭时取默认值，不中断）
  local p="$1" d="${2:-}" a=""
  read -r -p "$p${d:+ [$d]}: " a || a="$d"; echo "${a:-$d}"
}
genkey(){ local pfx="$1"; echo "${pfx}-$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)"; }

echo "==== magpie-gw 交互式部署 ===="
TS_AUTHKEY="${TS_AUTHKEY:-$(ask "Tailscale 预授权密钥 authkey" "")}"
[ -n "$TS_AUTHKEY" ] || { echo "[FATAL] authkey 必填" >&2; exit 1; }
# 实测（2026-12-12）：tskey-api- 开头的是「API key」（管理接口用），不能当 authkey 登录节点——报 invalid key: unable to validate API key
case "$TS_AUTHKEY" in
  tskey-auth-*) : ;;
  tskey-api-*) echo "[FATAL] 你填的是 API key（tskey-api-…），节点登录需要 Auth key（tskey-auth-…）" >&2
              echo "       生成: Tailscale 管理台 → Settings → Keys → Generate auth key（勾选 Reusable）" >&2; exit 1 ;;
  *) echo "[警告] authkey 前缀不是 tskey-auth-，请确认来源（admin 网络设置 → Keys → Auth key）" >&2 ;;
esac
WEB_KEY="${WEB_KEY:-$(ask "面板登录 web_key（回车=自动生成）" "$(genkey web)")}"
GK_DEPLOY="${GK_DEPLOY:-$(ask "网关 Key·部署测试（回车=自动生成 deploy-）" "$(genkey deploy)")}"
GK_USAGE="${GK_USAGE:-$(ask "网关 Key·正常使用主 Key（回车=自动生成 usage-）" "$(genkey usage)")}"
GK_DEV="${GK_DEV:-$(ask "网关 Key·开发（回车=自动生成 dev-）" "$(genkey dev)")}"
# ── LAN IP 自动推断（docker-in-docker：kit 容器自身的 IP ≠ 宿主 LAN IP）──────
# 探测链：① 借 docker.sock 起临时 --network host 容器，在宿主网络栈里查默认路由 src
#         ② host 栈 hostname -I 取首个非 docker 网段地址
#         ③ 兜底：kit 容器自身 IP（WARN：多半不是宿主 LAN IP，请手动确认）
detect_host_lan_ip() {
  local img ip
  for img in "${KIT_IMAGE:-ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest}" "alpine:3.19"; do
    ip="$(docker run --rm --network host --entrypoint sh "$img" \
        -c 'ip -4 route get 1.1.1.1 2>/dev/null' 2>/dev/null | grep -oE 'src [0-9.]+' | awk '{print $2}' | head -1)"
    [ -n "$ip" ] && { echo "$ip"; return 0; }
  done
  for img in "${KIT_IMAGE:-ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest}" "alpine:3.19"; do
    ip="$(docker run --rm --network host --entrypoint sh "$img" \
        -c 'hostname -I' 2>/dev/null | tr ' ' '\n' | grep -vE '^(172\.(1[6-9]|2[0-9]|3[01])\.|127\.)' | grep -E '^[0-9]+\.' | head -1)"
    [ -n "$ip" ] && { echo "$ip"; return 0; }
  done
  ip="$(ip -4 addr show scope global 2>/dev/null | grep -oE 'inet [0-9.]+' | head -1 | cut -d' ' -f2)"
  [ -n "$ip" ] && { echo "[WARN] LAN IP 推断只拿到 kit 容器自身 IP（$ip）——多半不是宿主 LAN IP，请手动确认" >&2; echo "$ip"; return 0; }
  echo ""
}
LAN_IP="${LAN_IP:-$(ask "局域网入口 IP（LAN :8000 发布地址；回车=自动推断）" "$(detect_host_lan_ip)")}"
TS_HOSTNAME="${TS_HOSTNAME:-$(ask "Tailscale 节点名" "magpie-ts")}"
MAGPIE_VER="${MAGPIE_VER:-$(ask "magpie 镜像 tag（stable=最新稳定版）" "stable")}"
PROXY="${PROXY:-$(ask "HTTP 代理（可选，回车跳过）" "")}"

# ── 备份仓（2026-12-10 批示：token env → 已有文件 → 交互输入）────────────────
BACKUP_REPO="${BACKUP_REPO:-zeek-zhao/backup}"
BACKUP_DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-magpie-gw}"
TOKEN_FILE="${GH_TOKEN_FILE:-$HOME/.config/magpie-gw/backup.token}"
if [ -n "${GH_TOKEN:-}" ]; then BACKUP_TOKEN="$GH_TOKEN";
elif [ -n "${GITHUB_TOKEN:-}" ]; then BACKUP_TOKEN="$GITHUB_TOKEN";
elif [ -f "$TOKEN_FILE" ] && [ -s "$TOKEN_FILE" ]; then BACKUP_TOKEN="$(cat "$TOKEN_FILE")";
else BACKUP_TOKEN="${BACKUP_TOKEN:-$(ask "备份仓 gh token（PAT·repo 权限，仅本地保存）" "")}"; fi
[ -n "$BACKUP_TOKEN" ] || echo "[WARN] 未提供备份仓 token：make-backup.sh 推送时会再询问"
mkdir -p "$(dirname "$TOKEN_FILE")" 2>/dev/null || true
[ -n "$BACKUP_TOKEN" ] && printf '%s' "$BACKUP_TOKEN" > "$TOKEN_FILE" && chmod 600 "$TOKEN_FILE" || true

# ── 生成真实 deploy-state.yaml ──
STAMP="$(date '+%F')"
cat > "$WORK/deploy-state.yaml" <<YEOF
meta:
  host: "$(hostname -s)"
  updated: "${STAMP}"
  lan_ip: "${LAN_IP}"
tailscale:
  node_name: ${TS_HOSTNAME}
  authkey: "${TS_AUTHKEY}"
  ts_ipv4: ""
magpie:
  channel: stable
  redact: "1"
  console: "2"
  providers: ""
credentials:
  web_key: "${WEB_KEY}"
  gateway_key_deploy: "${GK_DEPLOY}"
  gateway_key_usage: "${GK_USAGE}"
  gateway_key_dev: "${GK_DEV}"
backup:
  repo: "${BACKUP_REPO}"
  branch: main
  dir: "${BACKUP_DIR_IN_REPO}"
images:
  magpie_image: "ghcr.io/zeek-zhao/magpie:${MAGPIE_VER}"
  caddy_image: "${CADDY_IMAGE:-ghcr.io/zeek-zhao/caddy:2}"
YEOF
[ -n "$PROXY" ] && printf '  http_proxy: "%s"\n  https_proxy: "%s"\n' "$PROXY" "$PROXY" >> "$WORK/deploy-state.yaml"

# ── 备份 token 文件（compose env_file；仅本地，不入库）───────────────────────
mkdir -p "$WORK/deploy"
printf 'GH_TOKEN=%s\n' "$BACKUP_TOKEN" > "$WORK/deploy/backup.env"
chmod 600 "$WORK/deploy/backup.env" 2>/dev/null || true

# ── 生成样例配置（占位符化）──
sed -e "s|authkey: .*|authkey: \"tskey-auth-xxxx\"|" \
    -e "s|gateway_key_deploy: .*|gateway_key_deploy: \"deploy-xxxx\"|" \
    -e "s|gateway_key_usage: .*|gateway_key_usage: \"usage-xxxx\"|" \
    -e "s|gateway_key_dev: .*|gateway_key_dev: \"dev-xxxx\"|" \
    -e "s|web_key: .*|web_key: \"web-xxxx\"|" \
    "$WORK/deploy-state.yaml" > "$WORK/deploy-state.yaml.example"

# ── 落位部署物料并启动 ──
# state 必须落在 deploy/（deploy-up.sh 以 deploy/deploy-state.yaml 为事实源，2026-12-10 实测缺陷①）
mkdir -p "$WORK/deploy" "$WORK/caddy" "$WORK/tools"
mv "$WORK/deploy-state.yaml" "$WORK/deploy/deploy-state.yaml"
mv "$WORK/deploy-state.yaml.example" "$WORK/deploy/deploy-state.yaml.example"
cp "$KIT/deploy/deploy-up.sh" "$WORK/deploy/"
cp "$KIT/docker-compose.yml" "$WORK/"
cp "$KIT/caddy/Caddyfile" "$WORK/caddy/"
cp -r "$KIT/magpie" "$WORK/magpie" 2>/dev/null || true   # glue 入口，缺失则容器起不来（实测缺陷⑦）
cp "$KIT/tools/"*.sh "$WORK/tools/" 2>/dev/null || true   # 缺陷⑱：全量安装 tools（此前漏 fetch-config/gen-help/verify-gw 等，帮助页无法生成）
chmod +x "$WORK/deploy/deploy-up.sh" "$WORK/tools/"*.sh 2>/dev/null || true
# 缺陷⑭：kit 以 root 写宿主目录，上一轮的 root 属主产物会让宿主用户无法覆盖——每轮把整树归还宿主 UID
chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true
# 镜像内以 root 写文件，宿主机普通用户须可读写（实测缺陷②）
chmod -R a+rwX "$WORK" 2>/dev/null || chmod -R 777 "$WORK" || true   # 宿主普通用户须可读写（实测缺陷②；busybox 兜底 777）
cd "$WORK"
# DRYRUN=1：只生成配置并退出（CI/验证用；不启动服务）
if [ -n "${DRYRUN:-}" ]; then
  echo "[DRYRUN] 配置生成完毕，跳过启动 —— deploy/deploy-state.yaml 如下："
  cat "$WORK/deploy/deploy-state.yaml"
  exit 0
fi
# 缺陷⑭：本轮写入后再归还一次（含 STATE/证书等）
chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true

echo "==== 配置完成，启动服务 ===="
# kit 内 /work ↔ 宿主目录路径不同：相对 bind（./magpie、./caddy）必须按宿主真实路径解析，
# 否则 docker daemon 会在宿主根创建空的 /work/…（实测缺陷⑩：容器内 glue/Caddyfile 全空）
if MAGPIE_HOST_WORK="${HOST_WORK:-$WORK}" MAGPIE_UID="${MAGPIE_UID:-1000}" MAGPIE_GID="${MAGPIE_GID:-1000}" \
  ./deploy/deploy-up.sh up -d; then
  _up_ok=1
else
  _up_ok=0
fi
# 缺陷⑭：无论启动成败，先把产物归还宿主 UID
chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true
cat <<EOF

==== 运行指引 ====
栈状态/日志：
  docker compose -p magpie-gw ps            # 三容器健康状态
  docker logs -f magpie-gw-caddy            # 网关日志
日常操作（宿主直接跑，依赖 docker/openssl）：
  bash ~/.magpie-gw/deploy/deploy-up.sh up -d      # 启动/重建
  bash ~/.magpie-gw/deploy/redeploy-gw.sh upgrade  # 改配置后仅重建 magpie
  bash ~/.magpie-gw/deploy/redeploy-gw.sh reset    # 推倒重来（保留数据卷）
  bash ~/.magpie-gw/tools/verify-gw.sh all         # 全量自检（应 PASS=18）
访问入口（web_key 见 deploy/deploy-state.yaml）：
  https://<LAN_IP>:8000/?k=<web_key>   ·  https://<TS_IP>:443/?k=<web_key>（自签证书需信任一次）
  帮助页: https://<任一入口>/help（密码见备份仓 help_password）
EOF
if [ "$_up_ok" != 1 ]; then
  echo "[提示] 容器内自动启动未完成——请在宿主直接运行: bash ~/.magpie-gw/deploy/deploy-up.sh up -d"
  echo "       （若报 Permission denied: docker run --rm -v ~/.magpie-gw:/work ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest sh -c "chown -R 1000:1000 /work && chmod -R a+rwX /work")"
fi
sleep 6
# our-free-model 插件 upstream 缺陷补丁（2026-12-11 214 实测：attach 模式 403/404）
if docker exec magpie-gw true 2>/dev/null; then
  /kit/installer/patch-ofm-plugin.sh magpie-gw && docker restart magpie-gw >/dev/null 2>&1 && echo "[patch] 容器已重启使补丁生效"
else
  echo "[patch] magpie-gw 容器未运行，跳过补丁"
fi
TSIP=$(docker exec magpie-gw-ts tailscale ip -4 2>/dev/null | head -1)
THOST=$(docker exec magpie-gw-ts hostname 2>/dev/null || echo "${TS_HOSTNAME}")
if [ -n "$TSIP" ]; then
  sed -i -e "s|ts_ipv4: \"\"|ts_ipv4: \"${TSIP}\"|" -e "s|node_name: ${TS_HOSTNAME}|node_name: ${THOST}|" "$WORK/deploy/deploy-state.yaml"
  echo "TS IPv4: ${TSIP}  节点名: ${THOST}（已回填；tailnet 重名会自动加 -N 后缀）"
fi
echo "==== 部署完成（2026-12-10 v5 批示③：三份完整可点击 URL） ===="
# 面板入口 ×3（key 已拼接，点击即登录）
[ -n "$TSIP" ] && echo "[1] 面板·Tailscale 域名： https://${THOST}/?k=${WEB_KEY}"
[ -n "$TSIP" ] && echo "[2] 面板·Tailscale IPv4： https://${TSIP}/?k=${WEB_KEY}"
echo     "[3] 面板·出口 IP：        https://${LAN_IP}:8000/?k=${WEB_KEY}（自签证书需信任一次）"
# 网关 / MCP / 帮助页（主口径：Tailscale IPv4；域名与出口 IP 同路径替换即可）
GW_BASE="https://${TSIP:-<TS_IP>}"
echo "网关 /v1：   ${GW_BASE}/v1（Bearer <gateway_key_usage>；OpenAI 兼容）"
echo "MCP hub：   ${GW_BASE}/mcp/magpie/hub（Bearer 同网关 Key）"
echo "帮助页：    ${GW_BASE}/help"
echo "模型测试：tools/test-models.sh [URL]；MCP 测试：tools/test-mcp.sh [URL]"
echo "备份推送：tools/make-backup.sh → ${BACKUP_REPO}/${BACKUP_DIR_IN_REPO}/"