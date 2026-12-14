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
ARG UPSTREAM_IMAGE

# ---- builder：生成插件清单并安装（产物 /out/plugins） ------------------------
FROM node:22-bookworm-slim AS plugins-build
ARG GH_PROXY=""
ARG NPM_REGISTRY
RUN apt-get update && apt-get install -y --no-install-recommends jq python3 git curl ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && npm config set registry "${NPM_REGISTRY}" --global
WORKDIR /build
COPY tools/build/plugin-version-match.sh tools/build/gen-magpie-plugin-list.sh /build/tools/
COPY config/magpie/plugin-sources.yaml /build/config/magpie/
RUN chmod +x /build/tools/*.sh
# 官方版本号由 CI 显式传入（workflow 已用 GitHub API 解析；容器内不再自行解析——
# 教训：builder 内 curl api.github.com 匿名访问被限流 → 无法解析版本）
ARG MAGPIE_VER
RUN set -eux; \
    [ -n "${MAGPIE_VER}" ] || { echo "[magpie-build][FATAL] 缺少构建参数 MAGPIE_VER"; exit 1; }; \
    echo "[magpie-build] 官方版本 ${MAGPIE_VER}"; \
    /build/tools/gen-magpie-plugin-list.sh \
      --magpie-version "${MAGPIE_VER}" \
      --sources /build/config/magpie/plugin-sources.yaml \
      --out /out/magpie-gen --strict; \
    test -s /out/magpie-gen/plugins-package.json; \
    mkdir -p /out/plugins && cp /out/magpie-gen/plugins-package.json /out/plugins/package.json; \
    cd /out/plugins; \
    for _t in 1 2 3; do npm install --omit=dev --registry "${NPM_REGISTRY}" > /tmp/npmi.log 2>&1 && break || { [ "$_t" = 3 ] && { tail -30 /tmp/npmi.log; exit 1; }; sleep 10; }; done; \
    test -d /out/plugins/node_modules && [ -n "$(ls /out/plugins/node_modules | head -1)" ] || { echo "[magpie-build][FATAL] 插件安装为空"; exit 1; }

# ---- final：官方镜像 + 插件种子 + 入口（UPSTREAM_IMAGE 为文件顶部全局 ARG）----
FROM ${UPSTREAM_IMAGE}
USER root
COPY --from=plugins-build /out/plugins /opt/magpie-seed/plugins
COPY magpie/docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
# v20-P4.3（用户批示）：构建期烘焙插件——临时 HOME 里 plugin add 真实注册（plugins.yml+plugins/），
# 运行时整树拷贝零下载；每个插件 fail-soft（60s 超时），烘焙失败自动回退运行时下载兜底。
# v20-P4.6（用户批示：镜像内置插件）：烘焙=构建期 add 出注册表（plugins.yml）+整树。
# RF-005 M1 实锤：0.1.59xx 只认 plugins.yml 注册表，纯拷树不注册。
# 可靠化：timeout 180s + 失败重试 1 次；MAGPIE_PLUGIN_REGISTRY 构建参数可指国内镜像源。
ARG MAGPIE_PLUGIN_REGISTRY=""
RUN set -eu; mkdir -p /opt/magpie-baked; \
    export HOME=/opt/magpie-baked; \
    if [ -n "$MAGPIE_PLUGIN_REGISTRY" ]; then /magpie plugin registry "$MAGPIE_PLUGIN_REGISTRY" >/dev/null 2>&1 || true; fi; \
    if [ -f /opt/magpie-seed/plugins/package.json ]; then \
      sed -n 's/^\s*"\([^"]*\)":.*/\1/p' /opt/magpie-seed/plugins/package.json | while IFS= read -r _p; do \
        [ -n "$_p" ] || continue; \
        echo "[bake] plugin add $_p"; \
        timeout 180 /magpie plugin add "$_p" > /tmp/bake.log 2>&1 \
          || { tail -3 /tmp/bake.log; echo "[bake] retry $_p"; \
               timeout 180 /magpie plugin add "$_p" >> /tmp/bake.log 2>&1 \
               || { tail -3 /tmp/bake.log; echo "[bake][WARN] $_p 烘焙失败（运行时兜底下载）"; }; }; \
      done; \
    fi; \
    du -sh /opt/magpie-baked 2>/dev/null || true
# v20-P3（备份优化方案五）：/data 预建并归 1000:1000 —— 数据卷挂载点权限保障（升级 recreate 数据不丢）
RUN chmod +x /usr/local/bin/docker-entrypoint.sh && mkdir -p /config/magpie /data && chown 1000:1000 /data \
 && (command -v apk >/dev/null 2>&1 && apk add --no-cache gosu || (apt-get update -qq && apt-get install -y -qq --no-install-recommends gosu && rm -rf /var/lib/apt/lists/*))
# 卷：官方约定 /config（settings.json、gateway keys、插件运行时 Bun 均落此；容器重建即丢——D6 接受）
VOLUME ["/config"]
ENV MAGPIE_WEB_ADDR=0.0.0.0:3430
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
