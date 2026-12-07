# =============================================================================
# magpie/Dockerfile —— Magpie 自研镜像（RF v14 · D6）
# 官方稳定版 + plugin-sources.yaml 插件最新兼容版烘焙；由 CI mirror-sync nightly 构建。
# tag 规则：ghcr.io/zeek-zhao/magpie:<官方版本>-<YYYYMMDD-HHMM>（+ latest）
# 构建参数：--build-arg MAGPIE_UPSTREAM=ghcr.io/yetone/magpie@sha256:<digest>（CI 锁定）
#          --build-arg NPM_REGISTRY=https://registry.npmmirror.com
# 说明：
#   · builder 段用 node:22 跑 gen-magpie-plugin-list.sh（需 jq/python3/git）生成兼容清单并 npm install；
#   · final 段继承官方镜像（含 /magpie 静态二进制），插件以“种子目录”方式放在
#     /opt/magpie-seed/plugins，入口脚本首次启动复制到 $HOME/.config/magpie/plugins
#     （用户装的新插件落同一持久卷，重建即丢——D6 已确认接受）。
# =============================================================================
ARG NPM_REGISTRY="https://registry.npmmirror.com"

# ---- builder：生成插件清单并安装（产物 /out/plugins） ------------------------
FROM node:22-bookworm-slim AS plugins-build
ARG GH_PROXY=""
ARG NPM_REGISTRY
RUN apt-get update && apt-get install -y --no-install-recommends jq python3 git ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && npm config set registry "${NPM_REGISTRY}" --global
WORKDIR /build
COPY tools/build/plugin-version-match.sh tools/build/gen-magpie-plugin-list.sh /build/tools/
COPY config/magpie/plugin-sources.yaml /build/config/magpie/
RUN chmod +x /build/tools/*.sh
# UPSTREAM_IMAGE 形如 ghcr.io/yetone/magpie@sha256:... 或 :tag；从镜像标签解析版本号
ARG UPSTREAM_IMAGE
RUN set -eux; \
    MP_VER="$(printf '%s' "${UPSTREAM_IMAGE}" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)"; \
    if [ -z "${MP_VER}" ]; then \
      apt-get update >/dev/null 2>&1 && apt-get install -y --no-install-recommends skopeo >/dev/null 2>&1 || true; \
      MP_VER="$(curl -fsSL https://api.github.com/repos/yetone/magpie/releases/latest | grep -oE '"tag_name": *"v?[0-9.]+"' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"; \
    fi; \
    [ -n "${MP_VER}" ] || { echo "[magpie-build][FATAL] 无法解析官方版本号"; exit 1; }; \
    echo "[magpie-build] 官方版本 ${MP_VER}"; \
    /build/tools/gen-magpie-plugin-list.sh \
      --magpie-version "${MP_VER}" \
      --sources /build/config/magpie/plugin-sources.yaml \
      --out /out/magpie-gen --strict; \
    test -s /out/magpie-gen/plugins-package.json; \
    mkdir -p /out/plugins && cp /out/magpie-gen/plugins-package.json /out/plugins/package.json; \
    cd /out/plugins; \
    for _t in 1 2 3; do npm install --omit=dev --registry "${NPM_REGISTRY}" > /tmp/npmi.log 2>&1 && break || { [ "$_t" = 3 ] && { tail -30 /tmp/npmi.log; exit 1; }; sleep 10; }; done; \
    test -d /out/plugins/node_modules && [ -n "$(ls /out/plugins/node_modules | head -1)" ] || { echo "[magpie-build][FATAL] 插件安装为空"; exit 1; }

# ---- final：官方镜像 + 插件种子 + 入口 ---------------------------------------
ARG UPSTREAM_IMAGE
FROM ${UPSTREAM_IMAGE}
USER root
COPY --from=plugins-build /out/plugins /opt/magpie-seed/plugins
COPY magpie/docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh && mkdir -p /data
# 卷：配置/插件持久化（运行期手装插件落这里；容器重建即丢——D6 接受）
VOLUME ["/data"]
ENV MAGPIE_HOME=/data \
    MAGPIE_WEB_ADDR=0.0.0.0:3430
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
