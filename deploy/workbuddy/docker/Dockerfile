# syntax=docker/dockerfile:1
# =============================================================================
# Dockerfile —— WorkBuddy 部署镜像（单一入口，已合并原 workbuddy 增量层）
# 分支：deploy/workbuddy
#
# 设计要点
#   1. 单一 Dockerfile：devbox 基座 + Xray + render-config 一次构建，不再维护两份。
#   2. 配置零入库：镜像内 **不 COPY 任何业务配置**（xray/Caddyfile/gitconfig/tokens/SSH 等）。
#      全部由 /run/wb-config 只读挂载，容器启动时用 render-config 按 manifest 渲染落位。
#      见 config/manifest.yaml（目标路径 / 权限 / 归属都在清单里声明，路径为相对路径）。
#   3. 体积：SLIM=1（默认）清理构建缓存与无用索引；真正减重需从源码重建基座（见 docs）。
#   4. 兼容：未挂载 /run/wb-config 时跳过渲染，沿用基座自带配置，容器照常启动（VPN 降级）。
#
# 构建（在 deploy/workbuddy 目录执行）：
#   ./scripts/build-render.sh                 # 先产出 render-config 静态二进制
#   ./scripts/build-workbuddy.sh             # 构建上下文=deploy/workbuddy（含 render-config 二进制）
# =============================================================================

ARG DEVBOX_BASE=ghcr.io/zeek-zhao/devbox:latest
ARG XRAY_IMAGE=ghcr.io/xtls/xray-core:latest

# ---------- Stage 1: 提取 Xray 静态二进制（distroless，仅取 bin）----------
FROM ${XRAY_IMAGE} AS xray-src

# ---------- Stage 2: 运行镜像 ----------
FROM ${DEVBOX_BASE}

ARG SLIM=1

LABEL org.opencontainers.image.title="devbox-workbuddy" \
      org.opencontainers.image.description="devbox + Xray(VLESS-WS/XHTTP) + render-config（配置外挂）" \
      org.opencontainers.image.vendor="zeek.zhao"

# 1) 运行时二进制：Xray + 配置渲染器（均静态链接，无额外依赖）
COPY --from=xray-src /usr/local/bin/xray /usr/local/bin/xray
COPY scripts/render-config/bin/render-config /usr/local/bin/render-config
COPY docker/entrypoint-vpn.sh /usr/local/bin/entrypoint-vpn.sh

# 2) 只建目录、不落配置：/run/wb-config 由 compose 只读挂载
#    渲染目标目录也预先建好，避免首启因目录缺失失败
RUN chmod 0755 /usr/local/bin/xray /usr/local/bin/render-config /usr/local/bin/entrypoint-vpn.sh \
 && mkdir -p /run/wb-config /run/devbox/xray /etc/devbox/xray /etc/devbox/caddy /home/dev/.config/devbox /home/dev/.ssh \
 && chown -R dev:dev /home/dev/.config/devbox /home/dev/.ssh 2>/dev/null || true

# 3) SLIM：清理可再生的缓存/索引（不影响功能）。
#    注意：对「已构建好的基座镜像」做 rm 只产生 whiteout，不会缩小拉取体积；
#    真正减重需以 SLIM=1 从源码重建基座（跳过 Chrome/Playwright/Go 工具链等）。
RUN if [ "$SLIM" = "1" ]; then \
      rm -rf /var/lib/apt/lists/* \
             /root/.npm /root/.cache \
             /home/dev/.npm /home/dev/.cache/puppeteer /home/dev/.cache/ms-playwright \
             /tmp/* 2>/dev/null || true; \
    fi

# 4) 运行时开关：VPN 默认开启；配置目录可用 WB_CONFIG_DIR 覆盖
ENV ENABLE_VPN=1 \
    VLESS_PORT=10000 \
    VLESS_WS_PORT=10001 \
    VLESS_PATH=/vless \
    WB_CONFIG_DIR=/run/wb-config

EXPOSE 22 8080 10000 10001

# 入口：渲染配置 → 起 Xray → 交给 devbox 原 entrypoint（Caddy 前台守护）
ENTRYPOINT ["/usr/local/bin/entrypoint-vpn.sh"]
