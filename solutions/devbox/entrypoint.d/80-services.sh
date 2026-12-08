#!/usr/bin/env bash
# 80-services.sh —— 服务汇总 SERVICES.md + 自动备份守护
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

gen_services() {
  # v17 P4：SERVICES 渲染前的最终属主回收——启动期与 root 侧 dsh CLI 调用（bats 等）
  # 会在 ~/.dsh 留下 root 属主文件（settings.yaml/两档案补丁），dev 侧 dsh web 读不到
  chown -R "${DEV_USER:-dev}:${DEV_USER:-dev}" "/home/${DEV_USER:-dev}/.dsh/" 2>/dev/null || true
# ---------- 6.1) 服务汇总文件（TD-009/T13.4；TD-022/T1 改 gen-services-md.sh 统一生成+即用链接） ----------
SUMMARY="${RUN_DIR}/SERVICES.md"
ENABLE_DSH="${ENABLE_DSH:-0}" ENABLE_MAGPIE="${ENABLE_MAGPIE:-0}" MAGPIE_WEB_KEY="${MAGPIE_WEB_KEY:-}" \
  /usr/local/share/devbox/tools/runtime/gen-services-md.sh || log "警告：SERVICES.md 生成失败（gen-services-md.sh 非 0 退出）"

# v13 §5.4.2：磁盘水位写入 SERVICES.md（便于事后定位"磁盘打满致服务不可用"）
if [ -n "${DISK_AVAIL_MB:-}" ]; then
  printf '\n## 磁盘水位（v13）\n\n- /home 可用：%sMB（状态 %s）\n' \
    "${DISK_AVAIL_MB}" "${DEVBOX_LOW_DISK:-ok}" >> "$SUMMARY" 2>/dev/null || true
fi
# v11 A4 / v12：SERVICES.md 输出当前生效源 + 各端点连通性（与启动日志同口径，便于事后定位）；
# v12-2：github: 源插件（清单 spec 为 codeload tarball，构建期固化）在 GH 直连不可用且
#   无前缀时如实标注「需重建镜像更新」，不输出"已配置代理前缀可用"类误导信息。
if [ -s /var/lib/devbox/source-policy.env ]; then
  # shellcheck disable=SC1091
  . /var/lib/devbox/source-policy.env
  _GH_NOTE=""
  if [ "${SOURCE_GH_DIRECT:-0}" != "1" ] && [ -z "${SOURCE_GH_PROXY_PREFIX:-}" ] \
     && grep -qs 'https://github.com/' "${MAGPIE_DATA_DIR:-/mnt/magpie-data}/.config/magpie/plugins/package.json" 2>/dev/null; then
    _GH_NOTE='\n- **github: 源插件运行期不可原地更新**：当前 GitHub 直连不通且未配置 `GH_PROXY_PREFIX`，此类插件（清单 spec 为 `https://github.com/...` tarball）面板点更新会失败——需配置 `GH_PROXY_PREFIX` 后重建镜像，或在 GitHub 可达的环境更新。'
  fi
  printf '\n## 依赖源策略（v12 GitHub 优先探测）\n\n- 生效 registry：`%s`（模式 %s）\n- GitHub 直连：%s；加速前缀：`%s`\n- 探测连通性：github=%s / npmjs=%s / npmmirror=%s（探测时间 %s）\n- 代理：运行期走标准 `HTTP_PROXY`/`HTTPS_PROXY`（`GH_PROXY` 为构建期前缀语义，运行期已弃用）%b\n' \
    "${SOURCE_NPM_REGISTRY:-}" "${SOURCE_POLICY_MODE:-}" \
    "$([ "${SOURCE_GH_DIRECT:-0}" = 1 ] && echo 通 || echo 不通)" "${SOURCE_GH_PROXY_PREFIX:-<无>}" \
    "${SOURCE_PROBE_GITHUB:-?}" "${SOURCE_PROBE_NPMJS:-?}" "${SOURCE_PROBE_MIRROR:-?}" "${SOURCE_PROBED_AT:-?}" \
    "$_GH_NOTE" \
    >> "$SUMMARY" || log "警告：SERVICES.md 源策略段追加失败（不影响启动）"
  unset _GH_NOTE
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
  PUBLIC_URL="${PUBLIC_URL:-}" PUBLIC_HOST="${PUBLIC_HOST:-}" SCHEME="$SCHEME" WEB_PORT="${WEB_PORT:-8000}" \
  LAN_IP="${LAN_IP:-}" MAGICDNS_SUFFIX="${MAGICDNS_SUFFIX:-}" TS_HOSTNAME="${TS_HOSTNAME:-}" ENABLE_TAILSCALE="${ENABLE_TAILSCALE:-0}" \
  ENABLE_DSH="${ENABLE_DSH:-0}" ENABLE_MAGPIE="${ENABLE_MAGPIE:-0}" SHARECODE="${SC_VAL:-}" \
    bash "$HOMEPAGE_GEN" || log "警告：HomePage services.yaml 生成失败（gen-homepage-yaml.sh）"
else
  log "警告：缺少 gen-homepage-yaml.sh，HomePage 将使用静态骨架"
fi
# W4：gen-services-md.sh 会重写整个 SERVICES.md，故 VPN（本地）段须在其后再追加（幂等）
if [ "${ENABLE_VPN:-0}" = "1" ]; then
  WEB_PORT="${WEB_PORT:-8000}" bash /usr/local/share/devbox/tools/runtime/vpn-sub.sh --port "$WEB_PORT" --tls 0 >/dev/null 2>&1 \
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
     [ -d "${MAGPIE_DATA_DIR:-/mnt/magpie-data}/.config/magpie" ] || { log "备份跳过（magpie 容器卷不存在）"; continue; }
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
