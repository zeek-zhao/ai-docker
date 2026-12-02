# syntax=docker/dockerfile:1
# =============================================================================
# Dockerfile —— workbuddy 增量镜像：devbox + Xray(VLESS-XHTTP)
# 分支：deploy/workbuddy
# 设计：以 ghcr.io/zeek-zhao/devbox:latest 为基座，仅叠加 Xray 二进制与自启动封装。
#       不重建 devbox 的 4.88GB 工具链（Node/Go/Chrome/playwright 等），最终镜像
#       仅增加约 34MB（Xray 静态二进制），实现"优化大小"的目标。
# 构建：见 scripts/build-workbuddy.sh（自动打时间戳 tag + 保留 3 个 + latest）
#   docker build -f docker/Dockerfile -t workbuddy:YYYYMMDD-HHMM -t workbuddy:latest docker/
# =============================================================================

ARG DEVBOX_BASE=ghcr.io/zeek-zhao/devbox:latest
ARG XRAY_IMAGE=ghcr.io/xtls/xray-core:latest

# ---------- Stage 1: 从 Xray 官方镜像提取静态二进制（distroless，仅取 bin）----------
FROM ${XRAY_IMAGE} AS xray-src
# xray-core 官方镜像二进制路径：/usr/local/bin/xray（静态链接，无 libc 依赖）

# ---------- Stage 2: 增量基座 ----------
FROM ${DEVBOX_BASE}

LABEL org.opencontainers.image.title="devbox-workbuddy" \
      org.opencontainers.image.description="devbox + Xray VLESS-XHTTP (WorkBuddy deploy)" \
      org.opencontainers.image.vendor="zeek.zhao"

# 1) Xray 二进制（多阶段 COPY，零联网、零编译依赖）
COPY --from=xray-src /usr/local/bin/xray /usr/local/bin/xray

# 2) Xray 配置模板（含默认 UUID / path，可被 env 覆盖）
COPY xray/config.json /etc/devbox/xray/config.json

# 3) 覆盖 Caddyfile：在原路由基础上新增 /vless/*（置于 forward_auth 之前，免 web 登录鉴权）
COPY caddy/Caddyfile /etc/devbox/caddy/Caddyfile

# 4) VPN 启动封装：先拉起 Xray，再 exec 原 devbox entrypoint
COPY entrypoint-vpn.sh /usr/local/bin/entrypoint-vpn.sh
RUN chmod 0755 /usr/local/bin/entrypoint-vpn.sh /usr/local/bin/xray \
 && mkdir -p /run/devbox /etc/devbox/xray

# 5) 默认启用 VPN，监听 10000，XHTTP path=/vless
ENV ENABLE_VPN=1 \
    VLESS_PORT=10000 \
    VLESS_PATH=/vless

# 原 entrypoint 末尾 wait "$CADDY_PID"，Caddy 存活即容器存活；Xray 作为其子进程随容器生命周期
ENTRYPOINT ["/usr/local/bin/entrypoint-vpn.sh"]
