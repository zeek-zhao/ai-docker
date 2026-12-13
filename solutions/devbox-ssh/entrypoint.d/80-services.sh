#!/usr/bin/env bash
# 80-services.sh —— 服务汇总 SERVICES.md + HomePage 渲染（v21 纯化版：无 Magpie/Tailscale/DSH）
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# 文档编号：IMG-V21-80 · 版本：v1.0 · 2026-12-13 · 维护人：zeek.zhao
# shellcheck source=/dev/null

gen_services() {
# ---------- 6.1) 服务汇总文件（gen-services-md.sh 统一生成+即用链接） ----------
SUMMARY="${RUN_DIR}/SERVICES.md"
WEB_PORT="${WEB_PORT}" PORTAL_PASSWORD="${PORTAL_PASSWORD}" \
  /usr/local/share/devbox/tools/runtime/gen-services-md.sh || log "警告：SERVICES.md 生成失败（gen-services-md.sh 非 0 退出）"

# v13 §5.4.2：磁盘水位写入 SERVICES.md
if [ -n "${DISK_AVAIL_MB:-}" ]; then
  printf '\n## 磁盘水位（v13）\n\n- /home 可用：%sMB（状态 %s）\n' \
    "${DISK_AVAIL_MB}" "${DEVBOX_LOW_DISK:-ok}" >> "$SUMMARY" 2>/dev/null || true
fi

# v21：源策略段（无 magpie 插件注记）
if [ -s /var/lib/devbox/source-policy.env ]; then
  # shellcheck disable=SC1091
  . /var/lib/devbox/source-policy.env
  printf '\n## 依赖源策略\n\n- 生效 registry：`%s`（模式 %s）\n- GitHub 直连：%s；加速前缀：`%s`\n- 探测连通性：github=%s / npmjs=%s / npmmirror=%s（探测时间 %s）\n' \
    "${SOURCE_NPM_REGISTRY:-}" "${SOURCE_POLICY_MODE:-}" \
    "$([ "${SOURCE_GH_DIRECT:-0}" = 1 ] && echo 通 || echo 不通)" "${SOURCE_GH_PROXY_PREFIX:-<无>}" \
    "${SOURCE_PROBE_GITHUB:-?}" "${SOURCE_PROBE_NPMJS:-?}" "${SOURCE_PROBE_MIRROR:-?}" "${SOURCE_PROBED_AT:-?}" \
    >> "$SUMMARY" || log "警告：SERVICES.md 源策略段追加失败（不影响启动）"
fi

# v21：HomePage 渲染（卡片由 config hosts + 服务开关决定）
HOMEPAGE_GEN=/usr/local/share/devbox/tools/runtime/gen-homepage-yaml.sh
[ -f "$HOMEPAGE_GEN" ] || HOMEPAGE_GEN="$(cd "$(dirname "$0")/.." && pwd)/tools/runtime/gen-homepage-yaml.sh"
if [ -f "$HOMEPAGE_GEN" ]; then
  RUN_DIR="$RUN_DIR" WB_SECRET_PERSIST_DIR="${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}" DEV_USER="$DEV_USER" \
    DEV_PASSWORD="$DEV_PASSWORD" SCHEME="$SCHEME" WEB_PORT="${WEB_PORT}" \
    CADDY_HOSTS="${CADDY_HOSTS}" LAN_IP="${LAN_IP:-}" ENABLE_PORTAL_AUTH="${ENABLE_PORTAL_AUTH}" ENABLE_VPN="${ENABLE_VPN}" \
    SVC_FILEBROWSER="$SVC_FILEBROWSER" SVC_HOMEPAGE="$SVC_HOMEPAGE" SVC_TERMINAL="$SVC_TERMINAL" \
    bash "$HOMEPAGE_GEN" || log "警告：HomePage services.yaml 生成失败（gen-homepage-yaml.sh）"
else
  log "警告：缺少 gen-homepage-yaml.sh，HomePage 将使用静态骨架"
fi

# v21：VPN（本地）订阅段（gen-services-md.sh 之后追加，幂等）
if [ "${ENABLE_VPN:-0}" = "1" ]; then
  WEB_PORT="${WEB_PORT}" bash /usr/local/share/devbox/tools/runtime/vpn-sub.sh --port "$WEB_PORT" --tls 0 >/dev/null 2>&1 \
    || log "警告：VPN 本地订阅段追加失败，不影响启动"
fi
log "服务汇总已生成: docker exec $(hostname) cat /run/devbox/SERVICES.md"
echo "===== DevBox 服务一览（凭据与即用链接） ====="
cat "$SUMMARY" || true
echo "===== 以上为唯一凭据视图，重跑 gen-services-md.sh 可刷新 ====="
}
