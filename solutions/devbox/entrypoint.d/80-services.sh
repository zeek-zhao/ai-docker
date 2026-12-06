#!/usr/bin/env bash
# 80-services.sh —— 服务汇总 SERVICES.md + 自动备份守护
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

gen_services() {
# ---------- 6.1) 服务汇总文件（TD-009/T13.4；TD-022/T1 改 gen-services-md.sh 统一生成+即用链接） ----------
SUMMARY="${RUN_DIR}/SERVICES.md"
ENABLE_DSH="${ENABLE_DSH:-0}" ENABLE_MAGPIE="${ENABLE_MAGPIE:-0}" MAGPIE_WEB_KEY="${MAGPIE_WEB_KEY:-}" \
  /usr/local/share/devbox/tools/runtime/gen-services-md.sh || log "警告：SERVICES.md 生成失败（gen-services-md.sh 非 0 退出）"

# v11 A4：SERVICES.md 输出当前生效源 + 各端点连通性（与启动日志同口径，便于事后定位）
if [ -s /var/lib/devbox/source-policy.env ]; then
  # shellcheck disable=SC1091
  . /var/lib/devbox/source-policy.env
  printf '\n## 依赖源策略（v11 动态探测）\n\n- 生效 registry：`%s`（模式 %s）\n- GitHub 直连：%s；代理前缀：`%s`\n- 探测连通性：github=%s / npmjs=%s / npmmirror=%s（探测时间 %s）\n' \
    "${SOURCE_NPM_REGISTRY:-}" "${SOURCE_POLICY_MODE:-}" \
    "$([ "${SOURCE_GH_DIRECT:-0}" = 1 ] && echo 通 || echo 不通)" "${SOURCE_GH_PROXY_PREFIX:-<无>}" \
    "${SOURCE_PROBE_GITHUB:-?}" "${SOURCE_PROBE_NPMJS:-?}" "${SOURCE_PROBE_MIRROR:-?}" "${SOURCE_PROBED_AT:-?}" \
    >> "$SUMMARY" || log "警告：SERVICES.md 源策略段追加失败（不影响启动）"
fi

# v8 R4：HomePage 三链接动态生成（此时 DSH token / Magpie key / 凭据均已就绪）。
HOMEPAGE_GEN=/usr/local/share/devbox/tools/runtime/gen-homepage-yaml.sh
# 注意：脚本经 bash 调用，无需可执行位（-x）；用 -f 判定存在，否则 644 权限会误判"缺少"
[ -f "$HOMEPAGE_GEN" ] || HOMEPAGE_GEN="$(cd "$(dirname "$0")/.." && pwd)/tools/runtime/gen-homepage-yaml.sh"
if [ -f "$HOMEPAGE_GEN" ]; then
  # I7：sharecode 供 A 类分享链接拼接直达；显式 env 优先，空则落持久化文件（600）供重启沿用
  SC_VAL="${SHARECODE:-}"
  if [ -z "$SC_VAL" ]; then SC_VAL="$(cat "${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}/sharecode" 2>/dev/null || true)"; fi
  if [ -n "$SC_VAL" ] && [ ! -s "${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}/sharecode" ]; then
    printf '%s' "$SC_VAL" > "${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}/sharecode" 2>/dev/null || true
    chmod 600 "${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}/sharecode" 2>/dev/null || true
  fi
  RUN_DIR="$RUN_DIR" WB_SECRET_PERSIST_DIR="${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}" DEV_USER="$DEV_USER" DEV_PASSWORD="$DEV_PASSWORD" \
  PUBLIC_URL="${PUBLIC_URL:-}" PUBLIC_HOST="${PUBLIC_HOST:-}" SCHEME="$SCHEME" WEB_PORT="${WEB_PORT:-8080}" \
  ENABLE_DSH="${ENABLE_DSH:-0}" ENABLE_MAGPIE="${ENABLE_MAGPIE:-0}" SHARECODE="${SC_VAL:-}" \
    bash "$HOMEPAGE_GEN" || log "警告：HomePage services.yaml 生成失败（gen-homepage-yaml.sh）"
else
  log "警告：缺少 gen-homepage-yaml.sh，HomePage 将使用静态骨架"
fi
# W4：gen-services-md.sh 会重写整个 SERVICES.md，故 VPN（本地）段须在其后再追加（幂等）
if [ "${ENABLE_VPN:-0}" = "1" ]; then
  WEB_PORT="${WEB_PORT:-8080}" bash /usr/local/share/devbox/tools/runtime/vpn-sub.sh --port "$WEB_PORT" --tls 0 >/dev/null 2>&1 \
    || log "警告：VPN 本地订阅段追加失败，不影响启动"
fi
log "服务汇总已生成: docker exec $(hostname) cat /run/devbox/SERVICES.md"
# TD-022/T1：启动即打印唯一凭据视图（替代散落的完成提示）
echo "===== DevBox 服务一览（凭据与即用链接） ====="
cat "$SUMMARY" || true
echo "===== 以上为唯一凭据视图，重跑 gen-services-md.sh 可刷新 ====="

# M19/T19.7：Magpie 每日自动备份（默认关；ENABLE_MAGPIE_BACKUP=1 开启，GH_TOKEN 走容器 env 或密文还原产物）
if [ "${ENABLE_MAGPIE_BACKUP:-0}" = "1" ]; then
  (while true; do
     sleep "${MAGPIE_BACKUP_INTERVAL:-86400}"
     GH_SRC="${GH_TOKEN:-}"
     if [ -z "$GH_SRC" ] && [ -f "/home/$DEV_USER/.config/devbox/tokens.env" ]; then
       GH_SRC=$(grep -E "^GH_TOKEN=" "/home/$DEV_USER/.config/devbox/tokens.env" | tail -1 | cut -d= -f2-)
     fi
     [ -z "$GH_SRC" ] && { log "备份跳过（无 GH_TOKEN）"; continue; }
     [ -d "/home/$DEV_USER/.config/magpie" ] || { log "备份跳过（magpie 配置不存在）"; continue; }
     runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" GH_TOKEN="$GH_SRC" \
       MAGPIE_BACKUP_PASSPHRASE="${MAGPIE_BACKUP_PASSPHRASE:-GITHUB_TOKEN}" \
       /usr/local/bin/magpie-backup.sh >/dev/null 2>&1 \
       && log "Magpie 自动备份成功" || log "Magpie 自动备份失败（下轮重试）"
   done) &
  log "Magpie 自动备份已启用（每 $(( ${MAGPIE_BACKUP_INTERVAL:-86400} / 3600 ))h；compose: ENABLE_MAGPIE_BACKUP=1）"
fi

# M33 O6：dsh-market gist 数据定时备份（默认关；ENABLE_MARKET_BACKUP=1 开启；结果写日志文件供巡检）
if [ "${ENABLE_MARKET_BACKUP:-0}" = "1" ]; then
  mkdir -p /run/devbox/backup-logs
  (while true; do
     sleep "${MARKET_BACKUP_INTERVAL:-86400}"
     GH_SRC="${GH_TOKEN:-}"
     if [ -z "$GH_SRC" ] && [ -f "/home/$DEV_USER/.config/devbox/tokens.env" ]; then
       GH_SRC=$(grep -E "^GH_TOKEN=" "/home/$DEV_USER/.config/devbox/tokens.env" | tail -1 | cut -d= -f2-)
     fi
     [ -z "$GH_SRC" ] && { log "market 备份跳过（无 GH_TOKEN）"; continue; }
     _tg=/tmp/market-backup.$$.tgz
     runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
       sh -c "cd ~/.dsh && tar czf /tmp/market-user.tgz market 2>/dev/null" && mv /tmp/market-user.tgz "$_tg" || { printf '%s market-backup rc=1（打包失败）\n' "$(date '+%F %T')" >> /run/devbox/backup-logs/market.log; continue; }
     GH_TOKEN="$GH_SRC" gh gist edit "${DSH_MARKET_GIST:-}" "$_tg" >/dev/null 2>&1 && _rc=0 || _rc=1
     rm -f "$_tg"
     printf '%s market-backup rc=%s\n' "$(date '+%F %T')" "$_rc" >> /run/devbox/backup-logs/market.log
     [ "$_rc" -eq 0 ] && log "dsh-market 自动备份成功" || log "dsh-market 自动备份失败（详见 /run/devbox/backup-logs/market.log）"
   done) &
  log "dsh-market 自动备份已启用（每 $(( ${MARKET_BACKUP_INTERVAL:-86400} / 3600 ))h）"
fi

}
