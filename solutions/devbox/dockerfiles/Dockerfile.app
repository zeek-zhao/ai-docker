# =============================================================================
# Dockerfile.app —— devbox 应用层（SP-DVBOX-004 §2/§5 · IMG-LAYER-002 共享引擎）
#   FROM dvbox-ssh:ssh 内容层（digest 固定，经 SSH_IMAGE_REF 注入——共享引擎 from_external）
#   继承（免重编）：系统基座/语言工具链(nvm·go·bun·pytools)/omz+vim+LazyVim/
#                服务面(ttyd·filebrowser·caddy·homepage)/chrome/xray/render-config/
#                sshd+auth-gate/entrypoint 框架与 dvbox-ssh 配置集
#   应用差量：DSH CLI/插件骨架（dsh-build 独立阶段）+ devbox 入口扩展/配置/测试覆盖
# =============================================================================
ARG SSH_IMAGE_REF
ARG DSH_NODE_VERSION   # 全局 ARG（dsh-build 阶段 FROM 引用；值经 layers.yaml args 注入）
FROM ${SSH_IMAGE_REF}

# ── dsh-build：DSH CLI 全局 + 插件骨架（应用域自包含） ──
FROM node:${DSH_NODE_VERSION}-bookworm-slim AS dsh-build
ARG NPM_REGISTRY=https://registry.npmmirror.com
ARG DSH_VERSION=latest

RUN apt-get update && apt-get install -y --no-install-recommends jq python3 ca-certificates git \
 && rm -rf /var/lib/apt/lists/* \
 && npm config set registry "${NPM_REGISTRY}" --global \
 && npm install -g pnpm

WORKDIR /build
COPY tools/build/plugin-version-match.sh tools/build/gen-dsh-plugin-list.sh /build/tools/
COPY config/dsh/plugin-sources.yaml /build/config/dsh/
COPY config/dsh/cordis.yml config/dsh/cordis.patch.yml /build/config/dsh/
RUN chmod +x /build/tools/*.sh

RUN set -eux; \
    _r=0; for _t in 1 2 3 4; do RESOLVED="$(npm view --registry "${NPM_REGISTRY}" "@deepseek-ai/dsh@${DSH_VERSION}" version | tail -1 | tr -d '\"')" && [ -n "$RESOLVED" ] && _r=1 && break || sleep $((_t*5)); done; [ "$_r" = "1" ] || { echo "[dsh-build][FATAL] npm view 4 次均失败"; exit 1; }; \
    echo "[dsh-build] resolved=${RESOLVED}"; \
    ENGINE="$(npm view --registry "${NPM_REGISTRY}" "@deepseek-ai/dsh@${RESOLVED}" engines.node 2>/dev/null | tr -d '\"' || true)"; \
    NODEV="$(node --version | sed 's/^v//')"; \
    echo "[dsh-build] engines.node=${ENGINE:-未声明} node=${NODEV}"; \
    { for _t in 1 2 3; do npm install -g --prefix=/out/dsh-prefix --registry "${NPM_REGISTRY}" \
      --allow-scripts=@deepseek-ai/dsh-subprocess-local,koffi,node-pty,protobufjs \
      "@deepseek-ai/dsh@${RESOLVED}" > /tmp/dshi.log 2>&1 && break || { [ "$_t" = 3 ] && { tail -30 /tmp/dshi.log; exit 1; }; sleep 10; }; done; }; \
    printf 'DSH_VERSION="%s"\nNODE_VERSION="%s"\nDSH_ENGINE_NODE="%s"\n' "${RESOLVED}" "${NODEV}" "${ENGINE:-}" > /out/dsh-version.env; \
    cat /out/dsh-version.env

RUN set -eux; \
    . /out/dsh-version.env; \
    /build/tools/gen-dsh-plugin-list.sh --dsh-version "${DSH_VERSION}" \
      --sources /build/config/dsh/plugin-sources.yaml --out /out/skel-dsh > /tmp/gen.log 2>&1 \
      || { cat /tmp/gen.log; exit 1; }; \
    tail -5 /tmp/gen.log; \
    cp /build/config/dsh/cordis.yml /build/config/dsh/cordis.patch.yml /out/skel-dsh/; \
    printf 'registry=%s\nstore-dir=/home/dev/.pnpm-store\n' "${NPM_REGISTRY}" > /out/skel-dsh/.npmrc; \
    printf "\n# DL-009: 固定 pnpm store\nstoreDir: '/home/dev/.pnpm-store'\n" >> /out/skel-dsh/pnpm-workspace.yaml; \
    cd /out/skel-dsh; \
    pnpm install --frozen-lockfile=false --prefer-offline --registry "${NPM_REGISTRY}" \
      --allow-build=koffi,node-pty,protobufjs,esbuild,@swc/core > /tmp/pi.log 2>&1 \
      || { tail -30 /tmp/pi.log; exit 1; }; \
    _sp="$(pnpm store path 2>/dev/null || true)"; \
    _sc="$(pnpm config get store-dir 2>/dev/null || true)"; \
    { echo "$_sp" | grep -q "/home/dev/.pnpm-store" || echo "$_sc" | grep -q "/home/dev/.pnpm-store"; } \
      || { echo "storeDir 解析未命中 /home/dev/.pnpm-store（got path=$_sp config=$_sc）"; exit 1; }; \
    [ -d node_modules/@deepseek-ai ] || { echo "插件安装产物缺失 @deepseek-ai"; exit 1; }; \
    rm -rf node_modules/.cache /tmp/pi.log /tmp/gen.log /root/.cache/pnpm /root/.local/share/pnpm/store

RUN mkdir -p /out/dsh-global/node_modules /out/dsh-global/bin \
 && cp -a /out/dsh-prefix/lib/node_modules/. /out/dsh-global/node_modules/ \
 && cp -a /out/dsh-prefix/bin/. /out/dsh-global/bin/ \
 && rm -rf /out/dsh-prefix

# ── app：组装（覆盖 dvbox-ssh 同名件；增补 DSH/入口扩展） ──
FROM ${SSH_IMAGE_REF}
ARG DSH_VERSION=latest
ARG IMAGE_REVISION=unknown
LABEL org.opencontainers.image.revision="${IMAGE_REVISION}" \
      org.opencontainers.image.title="devbox" \
      org.opencontainers.image.source="https://github.com/zeek-zhao/ai-docker"
USER root
ENV LANG=zh_CN.UTF-8 \
    TZ=Asia/Shanghai \
    NVM_DIR=/opt/nvm \
    GOPATH=/home/dev/go \
    HOMEPAGE_PORT=3000 \
    ENABLE_VPN=0 VLESS_PORT=10000 VLESS_WS_PORT=10001 \
    DEVBOX_CONFIG_DIR=/opt/devbox/config WB_CONFIG_DIR=/run/wb-config

# DSH 成品（CLI 全局并入 nvm node；插件骨架入 skel；版本记录）
COPY --from=dsh-build /out/dsh-global/ /opt/dsh-global/
COPY --from=dsh-build /out/skel-dsh/ /etc/skel/.dsh/profiles/desktop/
COPY --from=dsh-build /out/dsh-version.env /opt/devbox/dsh-version.env
RUN set -eux; \
    NODE_ROOT="$(dirname "$(dirname "$(ls /opt/nvm/versions/node/*/bin/node | head -1)")")"; \
    cp -a /opt/dsh-global/node_modules/. "${NODE_ROOT}/lib/node_modules/"; \
    cp -a /opt/dsh-global/bin/. "${NODE_ROOT}/bin/"; \
    chmod +x "${NODE_ROOT}/bin"/dsh* 2>/dev/null || true; \
    for _b in "${NODE_ROOT}"/bin/dsh*; do ln -sf "$_b" /usr/local/bin/"$(basename "$_b")"; done; \
    rm -rf /opt/dsh-global; \
    . /opt/devbox/dsh-version.env; \
    BASE="$(python3 -c 'import json;d=json.load(open("/opt/devbox/versions.json"));print(d.get("base_ref",""))')"; \
    python3 -c 'import json,sys; d={"image":"devbox","base_ref":sys.argv[5],"dsh_version":sys.argv[1],"node_version":sys.argv[2],"dsh_engine_node":sys.argv[3],"built_at":sys.argv[4],"components":{"ssh":"dvbox-ssh","magpie":"dvbox-magpie(独立容器)","tailscale":"dvbox-ts(独立容器)"}}; open("/opt/devbox/versions.json","w").write(json.dumps(d,ensure_ascii=False,indent=2))' "${DSH_VERSION}" "${NODE_VERSION}" "${DSH_ENGINE_NODE:-}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${BASE}"; \
    ln -sf /usr/local/go/bin/go /usr/local/bin/go; \
    ln -sf /usr/local/go/bin/gofmt /usr/local/bin/gofmt; \
    cat /opt/devbox/versions.json

# devbox 配置/入口/测试覆盖（devbox 仓库为准；entrypoint.d 为超集含 magpie/dsh/tailscale 钩子）
COPY config/dsh/settings.yaml /etc/skel/.dsh/settings.yaml
COPY config/manifest.yaml config/values.default.yaml config/values.example.yaml /opt/devbox/config/
COPY config/vpn/ /opt/devbox/config/vpn/
COPY config/devbox/ /opt/devbox/config/devbox/
COPY config/templates/ /opt/devbox/config/templates/
COPY config/profiles/ /opt/devbox/config/profiles/
COPY config/homepage/ /opt/homepage/config/
COPY config/vpn/Caddyfile /etc/devbox/caddy/Caddyfile
COPY config/gitconfig /etc/gitconfig
COPY config/tmux/tmuxs /usr/local/bin/tmuxs
COPY config/tmux/tmux.conf.local /etc/skel/.tmux.conf.local
COPY tools/ /usr/local/share/devbox/tools/
COPY tools/runtime/*.sh tools/build/*.sh tools/ops/*.sh /usr/local/bin/
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY entrypoint.d/ /usr/local/bin/entrypoint.d/
COPY docker-compose.yml /opt/devbox/compose.yaml
COPY tests/ /usr/local/share/devbox/tests/
RUN chmod +x /usr/local/bin/entrypoint.sh /usr/local/bin/entrypoint.d/*.sh /usr/local/bin/tmuxs \
      /usr/local/bin/*.sh 2>/dev/null || true \
 && mkdir -p /home/dev/data /run/devbox \
 && chmod 755 /home/dev/data
EXPOSE 22 8080 10000 10001
