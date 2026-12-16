#!/usr/bin/env bash
# 代码目录：solutions/devbox/
# 分支：deploy/workbuddy
# 用途：devbox-ssh 容器入口 —— 唯一配置源加载 + 模块化调度 + 启动自检。
# v21 口径：/etc/devbox/config.yaml 为唯一输入源；无 Magpie/Tailscale/DSH（归各自方案）。
# 模块见 entrypoint.d/*.sh（05-vpn ~ 90-smoke），每模块只定义函数，全局状态在此初始化。
# 文档编号：IMG-V21-RT · 版本：v3.0 · 2026-12-13（v21 重构：config 驱动 + 最小暴露）
#
# TLS 模式（T22.2，需求方拍板默认 1）：https 自签 → secure context → tmux 拖选 OSC52 直进浏览器剪贴板
SCHEME=$([ "${ENABLE_TLS:-1}" = "1" ] && echo https || echo http)
set -euo pipefail
# v6.5 诊断：set -e 下失败命令静默退出（2026-12-09 crash-loop 排障实证），ERR trap 落一条
# 明确的失败位置日志（文件:行:命令），不改变任何控制流，生产保留无害。
trap 'log "启动失败（ERR trap）：文件=${BASH_SOURCE[1]:-$0} 行=${BASH_LINENO[0]} 命令=${BASH_COMMAND} 退出码=$?"' ERR

DEV_USER="${DEV_USER:-dev}"
HOST_UID="${HOST_UID:-1000}"
HOST_GID="${HOST_GID:-1000}"
DEV_PASSWORD="${DEV_PASSWORD:-}"
ROOT_PASSWORD="${ROOT_PASSWORD:-}"
# D37：gen-services-md.sh 为子进程，需导出凭据变量才能渲染进 SERVICES.md
export DEV_PASSWORD ROOT_PASSWORD DEV_PW_GENERATED
RUN_DIR=/run/devbox
# v8 R1/R4：凭证持久化目录统一变量（凭证库与 gen-homepage-yaml.sh 共用）；set -u 下必须先定义
WB_SECRET_PERSIST_DIR="${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}"

log() { echo "[entrypoint] $*"; }

# v8 R1：凭证分场景口径共享库（workbuddy 自动生成+持久化 / local 询问/随机 / STRICT 报错）。
# 位于 COPY tools/ 落地的 /usr/local/share/devbox/tools/runtime/；本地调试可用仓库路径兜底。
CRED_LIB="/usr/local/share/devbox/tools/runtime/credentials-lib.sh"
if [ ! -f "$CRED_LIB" ]; then
  CRED_LIB="$(cd "$(dirname "$0")/.." && pwd)/tools/runtime/credentials-lib.sh"
fi
if [ -f "$CRED_LIB" ]; then
  # shellcheck source=/dev/null
  . "$CRED_LIB"
else
  log "错误：找不到凭证库 $CRED_LIB，无法按场景处理凭证"
  exit 1
fi

# 顺序 source 所有模块；数值前缀即加载顺序（函数在此定义，main 在全部加载后按序调用）
MOD_DIR="$(cd "$(dirname "$0")/entrypoint.d" && pwd)"
for _f in "$MOD_DIR"/*.sh; do
  # shellcheck source=/dev/null
  . "$_f"
done

# 固定执行顺序，与原线性脚本逐段对应（只搬代码不改逻辑）：
#   原 entrypoint-vpn.sh(渲染+Xray) → base(权限/密码/SSH/auth/ttyd) → filebrowser(数据+系统视图)
#   → homepage → tailscale → Caddy(先监听) → magpie key 保障 → DSH → Magpie → SERVICES → wait
main() {
  load_config         # 04-config（v21）：唯一配置源加载（缺配置即报错退出并提示 init）
  start_vpn           # 05-vpn：render_config + Xray（UUID/开关均来自 config.yaml）
  start_base          # 10-base：用户/目录/权限 + SSH（key-only 口径）+ auth-gate + ttyd
  start_source_policy # 08-source-policy：动态源探测
  gen_services        # 80-services：SERVICES.md + homepage services.yaml（GW-6 提前：须先于 homepage 启动，否则首页无组名，verify FAIL）
  start_filebrowser   # 30-filebrowser：数据视图 + init_sys_view（开关来自 config）
  start_homepage      # 40-homepage：加载已生成的 services.yaml（GW-6 顺序修正）
  start_caddy         # 10-base：Caddy 先监听（gen 后的 Caddyfile.gen，hosts 多站点）
  verify_all          # 90-verify（v21）：启动后逐服务自检（PASS/FAIL 写日志）
  wait_forever        # 90-smoke：wait CADDY_PID 前台守护
}

# 运维/初始化路由（在配置检查之前：init 自身负责生成唯一配置源，其余透传）
case "${1:-}" in
  init) shift; exec /usr/local/share/devbox/tools/v21/init "$@" ;;
  config-push|devbox-config-push) shift; exec /usr/local/share/devbox/tools/v21/config-push "$@" ;;
  config-fetch|devbox-config-fetch) shift; exec /usr/local/share/devbox/tools/v21/config-fetch "$@" ;;
  sh|bash|devbox-verify|verify) exec "$@" ;;
esac

main "$@"
