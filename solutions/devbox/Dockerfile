# syntax=docker/dockerfile:1
# =============================================================================
# Dockerfile —— devbox 多阶段分层构建
# 文档编号：BD-001 · 版本：v1.0 · 2026-11-27 · 维护人：zeek.zhao
# 阶段：base → toolchain-build → config → services → final
# 构建：docker build --target final -t devbox:latest .
# 镜像源均由 ARG 集中管理，失效后一行覆盖切换（PLAN §12.5）
# =============================================================================

# 可按需换基础镜像源，如 docker.m.daocloud.io/library/ubuntu:24.04
ARG BASE_IMAGE=ubuntu@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b # 固定 digest（TD-012/T17.2）：基础镜像内容不可变，构建可复现；升级需显式更新此哈希
# v10 IMG3：xray 镜像锁 digest（同 BASE_IMAGE 口径，同 commit 两次构建内容一致）。
# 升级方式：docker buildx imagetools inspect ghcr.io/xtls/xray-core:latest 取 index digest 更新本行
# （weekly-maintenance 的 update-base-image.sh 已含自动跟进逻辑）。
ARG XRAY_IMAGE=ghcr.io/xtls/xray-core@sha256:9812e382e229e9ed63fd179bf1a4e3fe244c12ff3ae4fd8128745d79c87575ab
# M33：DSH/Node 全局 ARG（FROM node:${DSH_NODE_VERSION} 必须用全局声明，故置于首个 FROM 之前）
ARG DSH_VERSION=latest
ARG DSH_NODE_VERSION=lts
# WP-004（v10 V1）：Magpie 版本策略与 DSH 对齐——latest = 构建期跟随官方最新；
# 可显式覆盖（CI AUTO_UPDATE_DEPS=0 固定重建时由 workflow 传具体版本）。
# 解析失败回退上次可用版本并在构建日志告警（见 dsh-build 段解析 RUN）。
# 注意：FROM ghcr.io/yetone/magpie:<tag> 依赖官方镜像存在 latest tag（待真实构建验证）。
ARG MAGPIE_VERSION=latest

# -----------------------------------------------------------------------------
# Stage -1: xray-src —— 从官方 distroless 镜像提取静态二进制（仅取 bin）
# -----------------------------------------------------------------------------
FROM ${XRAY_IMAGE} AS xray-src

# -----------------------------------------------------------------------------
# Stage -2: magpie-src —— 从官方版本镜像提取静态二进制（WP-004 §1.2）
#   官方 ghcr.io/yetone/magpie:<版本> 有版本 tag（非仅 latest）。/magpie 为纯静态
#   Go 二进制，直接 COPY 进 final，替代原 GitHub release 下载方式。版本可追溯、
#   可复现；devbox 内仍以 magpie web 模式运行（鉴权/反代链依赖 web 而非镜像的 serve 入口）。
# -----------------------------------------------------------------------------
FROM ghcr.io/yetone/magpie:${MAGPIE_VERSION} AS magpie-src

# -----------------------------------------------------------------------------
# Stage 0: base —— 系统基座：国内源 / UTF-8 / 时区 / 系统工具 / C&C++ 工具链 / Git 预设
# -----------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS base

ARG APT_MIRROR=mirrors.aliyun.com
ARG TIMEZONE=Asia/Shanghai
ARG DEFAULT_LANG=zh_CN.UTF-8
ENV DEBIAN_FRONTEND=noninteractive \
    LANG=${DEFAULT_LANG} \
    TZ=${TIMEZONE}

# 1) apt 国内源（Ubuntu 24.04 使用 deb822 sources；兼容旧格式兜底）
#    bootstrap 阶段用 http：基础镜像尚无 ca-certificates，https 源无法握手；装包后再切 https（见 2.5）
RUN if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then \
      sed -i "s|http://archive.ubuntu.com|http://${APT_MIRROR}|g; s|http://security.ubuntu.com|http://${APT_MIRROR}|g; s|http://cn.archive.ubuntu.com|http://${APT_MIRROR}|g" /etc/apt/sources.list.d/ubuntu.sources; \
    elif [ -f /etc/apt/sources.list ]; then \
      sed -i "s|http://archive.ubuntu.com|http://${APT_MIRROR}|g; s|http://security.ubuntu.com|http://${APT_MIRROR}|g" /etc/apt/sources.list; \
    fi

# 2) 系统软件包（按类别分块；参照 docker-sample/docker/ubuntu24.04 分类，A 精简档）
#    单 RUN 安装 + 末尾清理 apt 缓存/lists，避免多层体积膨胀。
#    注：ripgrep/age/fzf 经 apt 提供官方打包二进制，等效于 toolchain 下载成品（已在评审记录）。
RUN apt-get update && apt-get install -y --no-install-recommends \
      # ── 类别 A1 · 系统基础 / 语言环境 ──
      locales tzdata ca-certificates curl wget sudo \
      gnupg dpkg-dev software-properties-common lsb-release bc nano \
      # ── 类别 A2 · 网络 / 终端 / SSH ──
      openssh-server openssh-client procps iproute2 \
      net-tools iputils-ping sshpass \
      # ── 类别 A3 · 文件 / 归档 / 文本 ──
      vim less tree unzip zip file xxd xz-utils rsync gawk \
      # ── 类别 A4 · Shell / 会话 / 监控 ──
      zsh tmux screen bash-completion htop \
      atop iotop iftop nload \
      # ── 类别 A5 · C/C++ 工具链（clang 编译器拉 LLVM ~167MB，A 档剔除，仅留 clang-format） ──
      build-essential gcc g++ make cmake ninja-build gdb pkg-config \
      clang-format autoconf automake libtool patchelf flex bison \
      # ── 类别 A6 · 开发库 ──
      libssl-dev libcurl4-openssl-dev zlib1g-dev libbz2-dev \
      libsqlite3-dev libxml2-dev libyaml-dev \
      # ── 类别 A7 · 现代 CLI（现代替代，体积极小） ──
      ripgrep fzf fontconfig silversearcher-ag fd-find bat ncdu btop \
      httpie tldr git-delta shfmt \
      # ── 类别 A8 · 版本控制 / 加解密 / 网络诊断 ──
      git age openssl jq socat nmap autossh expect \
      # ── 类别 A9 · 数据库客户端（不装服务端；mysql 客户端拉 core 60MB，A 档剔除） ──
      postgresql-client redis-tools \
      # ── 类别 A10 · Python 运行时（数据科学栈按 A 档排除，用 venv 按需装） ──
      python3 python3-pip python3-dev python3-venv \
 && ln -sf /usr/bin/fdfind /usr/local/bin/fd \
 && ln -sf /usr/bin/batcat /usr/local/bin/bat \
 && locale-gen zh_CN.UTF-8 en_US.UTF-8 \
 && update-locale LANG=${DEFAULT_LANG} \
 && ln -fs /usr/share/zoneinfo/${TIMEZONE} /etc/localtime \
 && dpkg-reconfigure -f noninteractive tzdata \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb \
    /usr/share/man/* /usr/share/info/* \
    /usr/share/doc/*/changelog.Debian.gz /usr/share/doc/*/changelog.gz \
    /root/.cache /tmp/*

# 2.5) 企业网私有 CA 注入 + apt 源升级 https（PLAN §12.5 换源指引配套；公网标准环境仅 .gitkeep，等效 no-op）
#      build.sh 构建前将宿主机 /usr/local/share/ca-certificates/*.crt 复制到 .buildctx/ca/；
#      toolchain-build/config/services 阶段经 FROM base 继承信任库，GitHub/镜像站 HTTPS 全通。
COPY .buildctx/ca/ /usr/local/share/ca-certificates/extra/
RUN update-ca-certificates \
 && if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then \
      sed -i "s|http://${APT_MIRROR}|https://${APT_MIRROR}|g" /etc/apt/sources.list.d/ubuntu.sources; \
    elif [ -f /etc/apt/sources.list ]; then \
      sed -i "s|http://${APT_MIRROR}|https://${APT_MIRROR}|g" /etc/apt/sources.list; \
    fi

# 3) Git 全局预设（PLAN §3.3，写入 /etc/gitconfig；运行时可被渲染产物 ~/.gitconfig 覆盖）
COPY config/gitconfig /etc/gitconfig

# -----------------------------------------------------------------------------
# Stage 0.5: devtools —— Python lint/test 工具集（A 精简档，避开数据科学栈大件）
#   参照 docker-sample/Dockerfile.base 的 pip 工具段；仅装 lint/format/test 小件，
#   TensorFlow/opencv/jupyter 等重依赖按 A 档排除（需要时用 venv 按需安装）。
# -----------------------------------------------------------------------------
FROM base AS devtools
# 装到独立 prefix（/opt/pytools）避免污染系统路径；final 用 COPY 合并，并以 PATH/PYTHONPATH 激活
ARG PY_PREFIX=/opt/pytools
ARG PIP_INDEX_URL=https://mirrors.aliyun.com/pypi/simple/
# 支持双镜像回落：主镜像 + 备用（网络波动时按序重试，见下方 for 循环）
ARG PIP_INDEX_URL_FALLBACK=https://mirrors.aliyun.com/pypi/simple/
# DL-009：pip 失败必须显式失败（原 `&& rm || true` 吞错导致 final COPY /opt/pytools
# 报 "failed to compute cache key: not found"）；加重试（2 镜像 × 2 次）。
RUN set -eux; _ok=0; \
    for idx in "${PIP_INDEX_URL}" "${PIP_INDEX_URL_FALLBACK}"; do \
      for i in 1 2; do \
        pip3 install --no-cache-dir --break-system-packages --prefix="${PY_PREFIX}" \
          -i "${idx}" \
          ruff mypy isort pylint flake8 autopep8 black pytest \
          pre-commit yamllint shellcheck-py && _ok=1 && break 2 || sleep 10; \
      done; \
    done; [ "$_ok" = "1" ] || { echo "[devtools][FATAL] pip install 均失败"; exit 1; }; \
    test -d "${PY_PREFIX}" && rm -rf /root/.cache/pip /tmp/pip-* 2>/dev/null || true

# -----------------------------------------------------------------------------
# Stage 1b: dsh-build —— DSH CLI + 插件骨架（M33 重构）
#   诉求：DSH 基于官方 node 镜像构建，做完 COPY 到 final；DSH 跟 latest 但解析成具体版本，
#         Node 用最新 LTS（与 final 的 nvm LTS 同为 v26.x，ABI 一致可直接 COPY）；
#         插件清单由 plugin-sources.yaml 动态生成 + plugin-version-match.sh 匹配兼容最新版。
#   产物：/out/skel-dsh/（插件骨架，final 拷至 /etc/skel/.dsh/profiles/desktop/）
#         /out/dsh-global/（DSH CLI 全局包，final 拷入 nvm node 的 lib/node_modules）
#         /out/dsh-version.env（解析后的 DSH/Node/cordis 版本，供 LABEL 与 versions.json）
# -----------------------------------------------------------------------------
FROM node:${DSH_NODE_VERSION}-bookworm-slim AS dsh-build
ARG NPM_REGISTRY=https://registry.npmmirror.com
ARG DSH_VERSION=latest
ARG GH_PROXY=""   # v11 C2：github: 源插件代理前缀（构建期透传给 magpie 插件清单生成器）
# v10 V2：Magpie 插件清单在本 stage 动态生成（本 stage 具备 node/npm/python3；MAGPIE_VERSION 与顶部一致）
ARG MAGPIE_VERSION=latest

# v10 V1：Magpie 二进制版本解析（与 DSH 同策略）——显式版本直用；latest 经 GitHub API 解析，
# 失败回退上次可用版本（LAST_GOOD_MAGPIE）并告警。产物 /out/magpie-version.env 供插件生成与 versions.json 使用。
RUN --mount=type=secret,id=gh_token,target=/run/secrets/gh_token,required=false set -eux; \
    if [ -n "${MAGPIE_VERSION}" ] && [ "${MAGPIE_VERSION}" != "latest" ]; then \
      MP_RESOLVED="${MAGPIE_VERSION#v}"; \
      echo "[magpie] 显式指定版本 ${MP_RESOLVED}"; \
    else \
      MP_RESOLVED="$(node -e ' \
        const fs=require("fs"); const h={"User-Agent":"devbox-build","Accept":"application/vnd.github+json"}; \
        try{const t=fs.readFileSync("/run/secrets/gh_token","utf8").trim(); if(t)h.Authorization="Bearer "+t;}catch(e){} \
        fetch("https://api.github.com/repos/yetone/magpie/releases/latest",{headers:h}) \
          .then(r=>{if(!r.ok)throw new Error("HTTP "+r.status);return r.json()}) \
          .then(j=>{const v=String(j.tag_name||"").replace(/^v/,""); if(!v)throw new Error("empty tag"); console.log(v)}) \
          .catch(()=>process.exit(1))' 2>/dev/null || true)"; \
      if [ -z "${MP_RESOLVED}" ]; then \
        MP_RESOLVED="0.1.5473"; \
        echo "[magpie][WARN] latest 解析失败（限流/网络？），回退上次可用版本 0.1.5473——本次构建未跟随最新，请排查后重建"; \
      else \
        echo "[magpie] latest -> ${MP_RESOLVED}"; \
      fi; \
    fi; \
    mkdir -p /out; \
    printf 'MAGPIE_RESOLVED="%s"\n' "${MP_RESOLVED}" > /out/magpie-version.env; \
    cat /out/magpie-version.env

# 生成/匹配工具依赖：jq、python3（官方 slim 镜像默认无）
RUN apt-get update && apt-get install -y --no-install-recommends jq python3 ca-certificates git \
 && rm -rf /var/lib/apt/lists/* \
 && npm config set registry "${NPM_REGISTRY}" --global \
 && npm install -g pnpm

WORKDIR /build
COPY tools/build/plugin-version-match.sh tools/build/gen-dsh-plugin-list.sh tools/build/gen-magpie-plugin-list.sh /build/tools/
COPY config/dsh/plugin-sources.yaml /build/config/dsh/
COPY config/dsh/cordis.yml config/dsh/cordis.patch.yml /build/config/dsh/
COPY config/magpie/plugin-sources.yaml /build/config/magpie/
RUN chmod +x /build/tools/*.sh

# 解析 DSH latest → 具体版本；校验 engines.node；装 DSH CLI 到独立 prefix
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

# 动态生成插件清单（兼容最新版）→ pnpm install
RUN set -eux; \
    . /out/dsh-version.env; \
    /build/tools/gen-dsh-plugin-list.sh --dsh-version "${DSH_VERSION}" \
      --sources /build/config/dsh/plugin-sources.yaml --out /out/skel-dsh > /tmp/gen.log 2>&1 \
      || { cat /tmp/gen.log; exit 1; }; \
    tail -5 /tmp/gen.log; \
    cp /build/config/dsh/cordis.yml /build/config/dsh/cordis.patch.yml /out/skel-dsh/; \
    printf 'registry=%s\nstore-dir=/home/dev/.pnpm-store\n' "${NPM_REGISTRY}" > /out/skel-dsh/.npmrc; \
    # DL-009 P0（build-time）：本段 pnpm 以 root 运行，node_modules/.modules.yaml 会记录
    # storeDir=/root/.local/share/pnpm/store/v11，而段尾又将该 store 删除 → 运行期 dev 用户
    # pnpm 解析出另一个 store，pnpm 拒绝一切 install/update（GUI 升级按钮全挂）。
    # 在 skel-dsh 的 pnpm-workspace.yaml 顶层固化 storeDir（与 .npmrc store-dir 一致，
    # 与调用用户无关），段尾的 /root store 清理不再影响记录。
    printf "\n# DL-009: 固定 pnpm store（构建期 root 安装遗留 /root store 记录已随镜像清理）\nstoreDir: '/home/dev/.pnpm-store'\n" >> /out/skel-dsh/pnpm-workspace.yaml; \
    cd /out/skel-dsh; \
    # v11 A5：显式 registry（skel-dsh 的 .npmrc 随镜像分发到运行期，运行期被 08-source-policy 生成的 ~/.npmrc 覆盖）
    pnpm install --frozen-lockfile=false --prefer-offline --registry "${NPM_REGISTRY}" \
      --allow-build=koffi,node-pty,protobufjs,esbuild,@swc/core > /tmp/pi.log 2>&1 \
      || { tail -30 /tmp/pi.log; exit 1; }; \
    tail -3 /tmp/pi.log; \
    # DL-010 校验：pnpm 12 的 .modules.yaml 不再记录 storeDir 字段（格式已变），
    # 改为校验配置解析：pnpm store path / config 必须命中 /home/dev/.pnpm-store；
    # 运行期由 60-dsh.sh 守卫兜底（幂等写 pnpm-workspace.yaml storeDir）。
    _sp="$(pnpm store path 2>/dev/null || true)"; \
    _sc="$(pnpm config get store-dir 2>/dev/null || true)"; \
    { echo "$_sp" | grep -q "/home/dev/.pnpm-store" || echo "$_sc" | grep -q "/home/dev/.pnpm-store"; } \
      || { echo "storeDir 解析未命中 /home/dev/.pnpm-store（got path=$_sp config=$_sc）"; exit 1; }; \
    [ -d node_modules/@deepseek-ai ] || { echo "插件安装产物缺失 @deepseek-ai"; exit 1; }; \
    rm -rf node_modules/.cache /tmp/pi.log /tmp/gen.log /root/.cache/pnpm /root/.local/share/pnpm/store

# v10 V2/D7：Magpie 插件清单构建期动态生成（→ /out/magpie-gen，final 前由 devtools 段 COPY 进 skel-magpie）
RUN set -eux; \
    . /out/magpie-version.env; \
    GH_PROXY_PREFIX="${GH_PROXY:-}" /build/tools/gen-magpie-plugin-list.sh \
      --magpie-version "${MAGPIE_RESOLVED}" \
      --sources /build/config/magpie/plugin-sources.yaml \
      --out /out/magpie-gen > /tmp/genmag.log 2>&1 \
      || { cat /tmp/genmag.log; exit 1; }; \
    tail -3 /tmp/genmag.log; \
    test -s /out/magpie-gen/plugins-package.json && test -s /out/magpie-gen/plugins.json; \
    rm -f /tmp/genmag.log

# 整理 DSH CLI 全局包目录（去掉 node 本体，只留 lib/node_modules 与 bin）
RUN mkdir -p /out/dsh-global/node_modules /out/dsh-global/bin \
 && cp -a /out/dsh-prefix/lib/node_modules/. /out/dsh-global/node_modules/ \
 && cp -a /out/dsh-prefix/bin/. /out/dsh-global/bin/ \
 && rm -rf /out/dsh-prefix

# -----------------------------------------------------------------------------
# Stage 1: toolchain-build —— 语言工具链下载/编译（成品入 final，编译工具链不入）
# -----------------------------------------------------------------------------
FROM base AS toolchain-build

ARG GH_PROXY=""
ARG NVM_REPO="https://github.com/nvm-sh/nvm.git"
# M15/D38：auto = 构建时解析最新稳定 tag（git ls-remote，无 API 限流）；也可显式钉版本（如 v0.40.3）
ARG NVM_VERSION=auto
ARG NVM_NODEJS_ORG_MIRROR=https://npmmirror.com/mirrors/node
ARG NPM_REGISTRY=https://registry.npmmirror.com
ARG GO_VERSION=auto
ARG GO_PROXY=https://goproxy.cn,direct

ENV NVM_DIR=/opt/nvm \
    NVM_NODEJS_ORG_MIRROR=${NVM_NODEJS_ORG_MIRROR} \
    GOBIN=/out/gobin \
    GOPATH=/out/gopath

# ── 类别 B1 · Node/NVM + 前端全局工具（PLAN §4.2；auto=解析最新稳定 tag） ──
RUN mkdir -p "${NVM_DIR}" \
 && if [ "${NVM_VERSION}" = "auto" ]; then \
      NVMTAG=""; for _i in 1 2 3 4 5; do NVMTAG="$(git ls-remote --tags --refs "${GH_PROXY}https://github.com/nvm-sh/nvm.git" | awk -F/ '{print $NF}' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -1)" && [ -n "$NVMTAG" ] && break; sleep $((_i*5)); done; [ -n "$NVMTAG" ] || NVMTAG="v22.14.0"; \
    else NVMTAG="${NVM_VERSION}"; fi \
 && echo "[nvm] version=${NVMTAG}" \
 && git clone --depth 1 --branch "${NVMTAG}" "${GH_PROXY}${NVM_REPO}" "${NVM_DIR}" \
 && . "${NVM_DIR}/nvm.sh" \
 && export NVM_NODEJS_ORG_MIRROR="https://cdn.npmmirror.com/binaries/node" \
 && nvm install --lts \
 && nvm alias default 'lts/*' \
 && npm config set registry "${NPM_REGISTRY}" \
 && { for _t in 1 2 3; do npm install -g --fetch-retries=4 --fetch-retry-maxtimeout=120000 --fetch-timeout=600000 pnpm yarn typescript tsx eslint prettier vite bats && break || { [ "$_t" = 3 ] && exit 1; sleep 10; }; done; } \
 && pnpm config set registry "${NPM_REGISTRY}" --global \
 && echo "[toolchain] DSH 已迁至独立 dsh-build 阶段（见下方 Stage 1b）" \
 && npm cache clean --force \
 && pnpm store prune \
 && { yarn cache clean --global 2>/dev/null || true; \
      rm -rf "${NVM_DIR}/.cache" /root/.cache/node/corepack /root/.cache/corepack /root/.yarn/cache \
             /tmp/nvm.* /tmp/node-v* 2>/dev/null || true; }

# ── 类别 B2 · Go 工具链（auto=从 go.dev 解析最新稳定版；PLAN §4.3） ──
RUN set -eux; \
    if [ "${GO_VERSION}" = "auto" ]; then \
      GO_VERSION="$(curl -fsSL 'https://go.dev/dl/?mode=json' | grep -o '"version": *"go[0-9.]*"' | head -1 | grep -o 'go[0-9.]*' | sed 's/^go//')"; \
    fi; \
    curl -fsSL -o /tmp/go.tgz "https://mirrors.aliyun.com/golang/go${GO_VERSION}.linux-amd64.tar.gz" \
 && tar -C /usr/local -xzf /tmp/go.tgz \
 && rm -f /tmp/go.tgz \
 && ln -sf /usr/local/go/bin/go /usr/local/bin/go && ln -sf /usr/local/go/bin/gofmt /usr/local/bin/gofmt \
 && ln -sf "$(ls /opt/nvm/versions/node/*/bin/bats | head -1)" /usr/local/bin/bats

# ── 类别 B3 · Go 通用工具链（GOBIN=/out/gobin，成品拷入 final 的 /usr/local/bin） ──
RUN go env -w GOPROXY="${GO_PROXY}" \
 && go install golang.org/x/tools/cmd/goimports@latest \
 && go install golang.org/x/tools/gopls@latest \
 && go install honnef.co/go/tools/cmd/staticcheck@latest \
 && go install github.com/go-delve/delve/cmd/dlv@latest \
 && go install github.com/golangci/golangci-lint/cmd/golangci-lint@latest \
 && go install github.com/gokcehan/lf@latest \
 && rm -rf /out/gopath/pkg /root/.cache/go-build /tmp/go-build*

# 4) auth-gate 会话鉴权微服务（R4 方案，源码在 config/caddy/authgate）
COPY config/caddy/authgate/ /src/authgate/
RUN cd /src/authgate \
 && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /out/auth-gate . \
 && rm -rf /src/authgate

# 5) Bun（magpie 插件 workspace 依赖管理；restore-notes §0/§2.1；M15/D38：auto=release 最新）
ARG BUN_VERSION=auto
RUN --mount=type=secret,id=gh_token,target=/run/secrets/gh_token,required=false set -eux; \
    if [ "${BUN_VERSION}" = "auto" ]; then \
      if [ -r /run/secrets/gh_token ]; then \
        BUNV="$(curl -fsSL -H "Authorization: Bearer $(cat /run/secrets/gh_token)" https://api.github.com/repos/oven-sh/bun/releases/latest | grep -o '"tag_name": *"[^"]*"' | cut -d'"' -f4)"; \
      else \
        BUNV="$(curl -fsSL https://api.github.com/repos/oven-sh/bun/releases/latest | grep -o '"tag_name": *"[^"]*"' | cut -d'"' -f4)"; \
      fi; \
    else BUNV="bun-${BUN_VERSION}"; fi \
 && echo "[bun] tag=${BUNV}" \
 && curl -fsSL -o /tmp/bun.zip \
      "${GH_PROXY}https://github.com/oven-sh/bun/releases/download/${BUNV}/bun-linux-x64.zip" \
 && cd /tmp && unzip -q bun.zip && mv bun-linux-x64/bun /usr/local/bin/bun \
 && chmod +x /usr/local/bin/bun && rm -rf /tmp/bun.zip /tmp/bun-linux-x64 \
 && bun --version

# -----------------------------------------------------------------------------
# ── 类别 B7 · Magpie 插件骨架（TD-003/Q3：page-free-tokens 本地 tgz 缺失已剔除，其余 bun install） ──
#    产物 /out/skel-magpie/ → final 拷至 /etc/skel/.config/magpie/
# v10 D7/V2：插件清单改为构建期由 gen-magpie-plugin-list.sh 动态生成（权威源 config/magpie/plugin-sources.yaml），
#   生成物 plugins-package.json / plugins.json 不再入库；mcp-hub-servers.json 为手工配置，保留。
COPY config/magpie/mcp-hub-servers.json /out/skel-magpie/
COPY --from=dsh-build /out/magpie-gen/plugins-package.json /out/skel-magpie/plugins/package.json
COPY --from=dsh-build /out/magpie-gen/plugins.json /out/skel-magpie/plugins.json
# v11 A5：显式 registry——避免 bun.lock 生成物记录官方源绝对地址（与运行期源策略统一走镜像源）
RUN cd /out/skel-magpie/plugins \
 && bun install --registry "${NPM_REGISTRY}" 2>&1 | tail -3 \
 && rm -rf /root/.bun/install/cache /root/.cache/bun 2>/dev/null || true


# Stage 2: config —— 交互环境：Oh My Zsh(ys) / vim-fast / LazyVim / tmux / tmuxs
# -----------------------------------------------------------------------------
FROM base AS config

ARG GH_PROXY=""
ARG OMZ_REPO="https://github.com/ohmyzsh/ohmyzsh.git"
ARG ZSH_AUTOSUGGESTIONS_REPO="https://github.com/zsh-users/zsh-autosuggestions.git"
ARG ZSH_SYNTAX_HIGHLIGHTING_REPO="https://github.com/zsh-users/zsh-syntax-highlighting.git"
ARG OH_MY_TMUX_REPO="https://github.com/gpakosz/.tmux.git"
ARG LAZYVIM_STARTER_REPO="https://github.com/LazyVim/starter.git"
ARG LAZYVIM_STARTER_BRANCH=main

# ── 类别 C1 · Oh My Zsh（系统级 /usr/share/oh-my-zsh）+ 插件（D19：主题 ys，p10k 移除） ──
RUN git clone --depth 1 "${GH_PROXY}${OMZ_REPO}" /usr/share/oh-my-zsh \
 && git clone --depth 1 "${GH_PROXY}${ZSH_AUTOSUGGESTIONS_REPO}" /usr/share/oh-my-zsh/custom/plugins/zsh-autosuggestions \
 && git clone --depth 1 "${GH_PROXY}${ZSH_SYNTAX_HIGHLIGHTING_REPO}" /usr/share/oh-my-zsh/custom/plugins/zsh-syntax-highlighting \
 && rm -rf /usr/share/oh-my-zsh/.git /usr/share/oh-my-zsh/custom/plugins/*/.git

# ── 类别 C2 · zsh/tmux 用户骨架（首次建用户即生效；tmuxs 见 config/tmux/tmuxs） ──
#    ubuntu 基础镜像 path-exclude 裁剪了 /usr/share/doc，omz fzf 插件 source 的示例脚本需从 fzf 源码补回（版本与 apt fzf 对齐）
COPY config/zsh/zshrc /etc/skel/.zshrc
RUN mkdir -p /usr/share/doc/fzf/examples \
 && curl -fsSL "https://raw.githubusercontent.com/junegunn/fzf/0.44.1/shell/key-bindings.zsh" -o /usr/share/doc/fzf/examples/key-bindings.zsh \
 && curl -fsSL "https://raw.githubusercontent.com/junegunn/fzf/0.44.1/shell/completion.zsh" -o /usr/share/doc/fzf/examples/completion.zsh
RUN git clone --depth 1 "${GH_PROXY}${OH_MY_TMUX_REPO}" /tmp/oh-my-tmux \
 && cp /tmp/oh-my-tmux/.tmux.conf /etc/skel/.tmux.conf \
 && cp /tmp/oh-my-tmux/.tmux.conf.local /etc/skel/.tmux.conf.local \
 && rm -rf /tmp/oh-my-tmux \
 && git clone --depth 1 "${GH_PROXY}https://github.com/tmux-plugins/tpm.git" /etc/skel/.tmux/plugins/tpm \
 && git clone --depth 1 "${GH_PROXY}https://github.com/tmux-plugins/tmux-resurrect.git" /etc/skel/.tmux/plugins/tmux-resurrect \
 && git clone --depth 1 "${GH_PROXY}https://github.com/tmux-plugins/tmux-continuum.git" /etc/skel/.tmux/plugins/tmux-continuum \
 && rm -rf /etc/skel/.tmux/plugins/*/.git

# ── 类别 C4 · LazyVim 骨架（首次启动 nvim 自动引导插件；PLAN §5.2） ──
RUN git clone --depth 1 --branch "${LAZYVIM_STARTER_BRANCH}" "${GH_PROXY}${LAZYVIM_STARTER_REPO}" /tmp/lazyvim \
 && rm -rf /etc/skel/.config/nvim \
 && mkdir -p /etc/skel/.config \
 && cp -r /tmp/lazyvim /etc/skel/.config/nvim \
 && rm -rf /etc/skel/.config/nvim/.git /etc/skel/.config/nvim/.github \
 && rm -rf /tmp/lazyvim

# ── 类别 C5 · tmux 插件项写入 .tmux.conf.local 尾部（resurrect/continuum） ──
RUN printf '\n# devbox: 会话保存/恢复插件（PLAN §5.3）\nset -g @plugin "tmux-plugins/tmux-resurrect"\nset -g @plugin "tmux-plugins/tmux-continuum"\nset -g @continuum-restore "on"\n' >> /etc/skel/.tmux.conf.local

# -----------------------------------------------------------------------------
# Stage 2b: vim-fast —— vim 8/9 编译版 + websimple 配置 + 中文文档（M8/D20，风格参照 vim_compile.sh/self.sh/doc_zh.sh）
# -----------------------------------------------------------------------------
FROM base AS vim-fast

ARG GH_PROXY=""
ARG VIM_FAST_REPO="https://gitee.com/mirrorvim/vim-fast.git"
ARG VIM_MIRROR_REPO="https://gitee.com/mirrors/vim.git"
ARG VIM_DOC_URL="https://gitee.com/mirrorvim/vim-fast/releases/download/v1.0.2/doc.tar.gz"
ARG VIM_NAME=zeek.zhao
ARG VIM_EMAIL="zeek.zhao/zeek.zhao@devops.com"

# ── 类别 D1 · vim-fast 编译依赖（python3-dev + ncurses；gcc 在 base 已具备） ──
RUN apt-get update \
 && apt-get install -y --no-install-recommends python3-dev libncurses5-dev libncursesw5-dev wget ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# ── 类别 D2 · vim-fast 配置落位（vimrc-no-plug → 身份化；CocInstall 段不启用） ──
#    只需 vimrc-no-plug 单个文件：改走 gitee raw 直下（67KB，绕开 git clone 大传输偶发 RPC reset）
ARG VIM_FAST_RAW="https://gitee.com/mirrorvim/vim-fast/raw/master/vimrc-no-plug"
# DL-009：gitee TLS 偶发 reset（curl exit 35）→ 重试 4 次，间隔递增；仍失败则显式报错
RUN set -eux; _ok=0; \
    for i in 1 2 3 4; do \
      curl -fsSL --retry 2 -o /root/.vimrc "${VIM_FAST_RAW}" && _ok=1 && break || sleep $((i*5)); \
    done; [ "$_ok" = "1" ] || { echo "[vim-fast][FATAL] vimrc-no-plug 下载 4 次均失败"; exit 1; }; \
    sed -i "s/chenxuan[^5]/${VIM_NAME}'/g" /root/.vimrc \
 && sed -i "s/ chenxuan/ ${VIM_NAME}/g" /root/.vimrc \
 && VIM_ADDR="$(echo "${VIM_EMAIL}" | awk -F/ '{print $NF}')" \
 && sed -i "s|^iab ;e .*|iab ;e ${VIM_ADDR}|" /root/.vimrc

# ── 类别 D3 · 编译安装 vim（huge + multibyte + python3 dynamic；顶替系统 vim） ──
#    注：上游 --enable-pythoninterp 为 python2 interp（需 python-dev），ubuntu 24.04 无 python2，故仅保留 python3
#    源码改走 GitHub codeload tarball（18MB 单文件）：gitee git clone 大传输偶发 RPC reset；固定 tag 可复现
ARG VIM_SRC_URL="https://codeload.github.com/vim/vim/tar.gz/refs/tags/v9.1.1000"
RUN curl -fsSL -o /tmp/vim-src.tar.gz "${VIM_SRC_URL}" \
 && mkdir -p /tmp/vim-src \
 && tar -xzf /tmp/vim-src.tar.gz -C /tmp/vim-src --strip-components=1 \
 && rm -f /tmp/vim-src.tar.gz \
 && cd /tmp/vim-src \
 && ./configure --with-features=huge --enable-multibyte \
      --enable-python3interp=dynamic \
      --enable-gui=auto --enable-cscope --enable-largefile --enable-fail-if-missing \
      --prefix=/usr \
 && make -j"$(nproc)" \
 && rm -f /usr/bin/ex /usr/bin/view /usr/bin/rview /usr/bin/rvim /usr/bin/vimdiff \
         /usr/bin/evim /usr/bin/gview /usr/bin/gvim /usr/bin/gex \
 && make install \
 && rm -rf /tmp/vim-src \
 && vim --version | head -2

# ── 类别 D4 · 中文帮助文档（doc_zh.sh v1.0.2；非必需增强，下载失败不阻塞构建） ──
RUN mkdir -p /root/.vim \
 && ( curl -fsSL --max-time 60 -o /tmp/vim-doc.tar.gz "${VIM_DOC_URL}" \
      && tar -C /tmp -xzf /tmp/vim-doc.tar.gz \
      && mv /tmp/vimcdoc/doc /root/.vim/doc \
      && echo "[vim-doc] 中文帮助已安装" \
      || echo "[vim-doc] 下载不可用，跳过（不影响 vim 功能）" ) \
 && rm -rf /tmp/vim-doc.tar.gz /tmp/vimcdoc

# -----------------------------------------------------------------------------
# Stage 3: services —— 服务二进制：ttyd / filebrowser / Caddy / HomePage / Tailscale
# -----------------------------------------------------------------------------
FROM base AS services

ARG GH_PROXY=""
# M15/D38：auto = 构建时解析最新 release（GHA runner 匿名 API 限流经 secret gh_token 解；本地构建匿名即可）
ARG TTYD_VERSION=auto
ARG LAZYGIT_VERSION=auto
ARG DUST_VERSION=auto
ARG FILEBROWSER_VERSION=auto
ARG TAILSCALE_VERSION=auto
# WP-004（v10 V1）：Magpie 版本继承顶部全局 ARG（latest 或具体版本 tag）
ARG MAGPIE_VERSION
ARG CADDY_DOWNLOAD_URL="https://caddyserver.com/api/download?os=linux&arch=amd64"
# 注：鉴权由独立 auth-gate + Caddy forward_auth 完成，无需额外 Caddy 模块

RUN set -eux; mkdir -p /out /opt

# ── 类别 E0 · 版本探测（auto 汇总到 /out/versions.env；失败回退稳定版） ──
RUN --mount=type=secret,id=gh_token,target=/run/secrets/gh_token,required=false set -eux; \
    if [ -r /run/secrets/gh_token ]; then \
      gh_latest() { curl -fsSL -H "Authorization: Bearer $(cat /run/secrets/gh_token)" "https://api.github.com/repos/$1/releases/latest" | grep -o '"tag_name": *"[^"]*"' | cut -d'"' -f4; }; \
    else \
      gh_latest() { curl -fsSL "https://api.github.com/repos/$1/releases/latest" | grep -o '"tag_name": *"[^"]*"' | cut -d'"' -f4; }; \
    fi; \
    TTYD_V="${TTYD_VERSION}";  [ "${TTYD_V}" = "auto" ]  && { TTYD_V="$(gh_latest tsl0922/ttyd)" || TTYD_V=""; }; [ -z "${TTYD_V}" ] && TTYD_V="1.7.7"; \
    LG_V="${LAZYGIT_VERSION}"; [ "${LG_V}" = "auto" ]   && { LG_V="$(gh_latest jesseduffield/lazygit)" || LG_V=""; }; [ -z "${LG_V}" ] && LG_V="v0.66.3"; \
    DUST_V="${DUST_VERSION}";  [ "${DUST_V}" = "auto" ] && { DUST_V="$(gh_latest bootandy/dust)" || DUST_V=""; }; [ -z "${DUST_V}" ] && DUST_V="v1.2.8"; \
    FB_V="${FILEBROWSER_VERSION}"; [ "${FB_V}" = "auto" ] && { FB_V="$(gh_latest filebrowser/filebrowser)" || FB_V=""; }; [ -z "${FB_V}" ] && { echo "[filebrowser] 探测失败，回退 v2.63.23"; FB_V="v2.63.23"; }; \
    MP_V="${MAGPIE_VERSION}";  [ -z "${MP_V}" ] && MP_V="latest"; \
    printf 'TTYD_V=%s\nLG_V=%s\nDUST_V=%s\nFB_V=%s\nMP_V=%s\n' "${TTYD_V}" "${LG_V}" "${DUST_V}" "${FB_V}" "${MP_V}" > /out/versions.env; \
    cat /out/versions.env

# ── 类别 E1 · 增强 CLI：lazygit + dust（版本见 /out/versions.env） ──
RUN . /out/versions.env \
 && curl -fsSL "${GH_PROXY}https://github.com/jesseduffield/lazygit/releases/download/${LG_V}/lazygit_${LG_V#v}_Linux_x86_64.tar.gz" \
      | tar -xz -C /out lazygit \
 && curl -fsSL "${GH_PROXY}https://github.com/bootandy/dust/releases/download/${DUST_V}/dust-${DUST_V}-x86_64-unknown-linux-gnu.tar.gz" \
      | tar -xz -C /out --strip-components=1 dust-${DUST_V}-x86_64-unknown-linux-gnu/dust \
 && chmod +x /out/lazygit /out/dust

# ── 类别 E2 · ttyd Web 终端（静态二进制） ──
RUN . /out/versions.env \
 && curl -fsSL -o /out/ttyd \
      "${GH_PROXY}https://github.com/tsl0922/ttyd/releases/download/${TTYD_V}/ttyd.x86_64" \
 && chmod +x /out/ttyd

# ── 类别 E3 · filebrowser 文件共享（版本见 /out/versions.env） ──
RUN . /out/versions.env \
 && curl -fsSL -o /tmp/fb.tar.gz \
      "${GH_PROXY}https://github.com/filebrowser/filebrowser/releases/download/${FB_V}/linux-amd64-filebrowser.tar.gz" \
 && tar -C /out -xzf /tmp/fb.tar.gz filebrowser && rm -f /tmp/fb.tar.gz

# ── 类别 E4 · Caddy（caddyserver.com 官方在线构建，标准模块） ──
RUN set -eux; _ok=0; \
    for i in 1 2 3 4; do \
      curl --http1.1 -fsSL -o /out/caddy "${CADDY_DOWNLOAD_URL}" && _ok=1 && break || rm -f /out/caddy && sleep $((i*5)); \
    done; [ "$_ok" = "1" ] || { echo "[caddy][FATAL] 下载 4 次均失败"; exit 1; }; chmod +x /out/caddy

# ── 类别 E5 · Magpie CLI（WP-004）：从官方版本镜像 magpie-src 提取静态二进制，
#     替代原 GitHub release 下载。版本策略与 DSH 一致：latest 构建期解析，可显式覆盖（v10 V1）。
#     /magpie 为纯静态 Go 二进制，无 glibc 依赖，注入 devbox 单容器后以 magpie web 模式运行。
COPY --from=magpie-src /magpie /out/magpie
# v10 修复（CI smoke B10.1 实测）：versions.json 以二进制实际版本为权威源——
# ghcr latest 指向的二进制（0.1.5822）会领先 GitHub API releases/latest（0.1.5821），
# dsh-build 段按 API 推断的 MAGPIE_RESOLVED 与二进制必然存在漂移；此处直接捕获二进制版本覆盖。
# 文件放 /tmp（services /out 会被 final 整体拷入 /usr/local/bin，不能混入 env 文件）。
RUN chmod +x /out/magpie; \
    MP_BIN="$(/out/magpie --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"; \
    [ -n "${MP_BIN}" ] || { echo "[magpie][ERROR] 无法从二进制获取版本"; /out/magpie --version || true; exit 1; }; \
    echo "[magpie] 二进制实际版本 ${MP_BIN}"; \
    printf 'MAGPIE_RESOLVED="%s"\n' "${MP_BIN}" > /tmp/magpie-version.env

# ── 类别 E6 · HomePage —— 已移除发布包下载（v2 起无二进制资产，D5 变更）；
#    改由独立阶段 homepage-src 从官方镜像提取，见 final 之前定义。

# ── 类别 E7 · Tailscale（用户态；auto = pkgs.tailscale.com stable 最新） ──
RUN set -eux; \
    TSV="${TAILSCALE_VERSION}"; \
    if [ "${TSV}" = "auto" ]; then \
      TSV="$(curl -fsSL 'https://pkgs.tailscale.com/stable/?mode=json' | grep -o '"Version": *"[^"]*"' | head -1 | cut -d'"' -f4)"; \
    fi; \
    echo "${TSV}" > /out/tailscale-version \
 && curl -fsSL -o /tmp/ts.tgz "https://pkgs.tailscale.com/stable/tailscale_${TSV}_amd64.tgz" \
 && tar -C /tmp -xzf /tmp/ts.tgz \
 && cp "/tmp/tailscale_${TSV}_amd64/tailscale" "/tmp/tailscale_${TSV}_amd64/tailscaled" /out/ \
 && rm -rf /tmp/ts.tgz "/tmp/tailscale_${TSV}_amd64"

# ── 类别 E8 · 开发辅助工具（yq / hadolint / repo launcher） ──
RUN curl -fsSL -o /out/yq \
      "${GH_PROXY}https://github.com/mikefarah/yq/releases/latest/download/yq_linux_amd64" \
 && curl -fsSL -o /out/hadolint \
      "${GH_PROXY}https://github.com/hadolint/hadolint/releases/latest/download/hadolint-Linux-x86_64" \
 && curl -fsSL -o /out/repo \
      "https://storage.googleapis.com/git-repo-downloads/repo" \
 && chmod +x /out/yq /out/hadolint /out/repo \
 && /out/yq --version \
 && /out/hadolint --version \
 && head -1 /out/repo | grep -q python

# -----------------------------------------------------------------------------
# Stage 3b: homepage-src —— HomePage 成品直取官方镜像（D5：v2 起无二进制资产，改镜像提取）
# -----------------------------------------------------------------------------
FROM ghcr.io/gethomepage/homepage:latest AS homepage-src

# -----------------------------------------------------------------------------
# Stage 4: final —— 合并成品，启动入口，清理
# -----------------------------------------------------------------------------
FROM base AS final

# I8：镜像与 commit 的元数据可追溯——CI 经 build-args 传 IMAGE_REVISION（github.sha），
# 本地构建留空回退 unknown，不再靠外部 CI head_sha 人工核对。
ARG IMAGE_REVISION=unknown
LABEL org.opencontainers.image.revision="${IMAGE_REVISION}" \
      org.opencontainers.image.title="devbox" \
      org.opencontainers.image.source="https://github.com/zeek-zhao/ai-docker"

# WP-004：继承顶部全局 ARG，用于 versions.json 写入 magpie_version（与 DSH 一致可追溯）
ARG MAGPIE_VERSION
ARG DEFAULT_LANG=zh_CN.UTF-8
ENV LANG=${DEFAULT_LANG} \
    TZ=Asia/Shanghai \
    NVM_DIR=/opt/nvm \
    GOPATH=/home/dev/go \
    NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt \
    PATH="/opt/pytools/local/bin:${PATH}" \
    PYTHONPATH="/opt/pytools/local/lib/python3.12/dist-packages"

# ── 类别 F1 · 语言工具链成品（Node/NVM 全局包随 NVM 目录进入；Go 工具链本体保留供日常开发） ──
COPY --from=toolchain-build /opt/nvm /opt/nvm
COPY --from=toolchain-build /usr/local/go /usr/local/go
COPY --from=toolchain-build /out/gobin/ /usr/local/bin/
COPY --from=toolchain-build /out/auth-gate /usr/local/bin/auth-gate
COPY --from=toolchain-build /usr/local/bin/bun /usr/local/bin/bun
RUN ln -sf "$(ls /opt/nvm/versions/node/*/bin/bats | head -1)" /usr/local/bin/bats
# M33：DSH 插件骨架来自独立 dsh-build 阶段（官方 node 镜像 + 动态生成的兼容最新版清单）
COPY --from=dsh-build /out/skel-dsh/ /etc/skel/.dsh/profiles/desktop/
COPY --from=dsh-build /out/dsh-global/ /opt/dsh-global/
COPY --from=dsh-build /out/dsh-version.env /opt/devbox/dsh-version.env
# v10 修复：Magpie 版本以二进制实际版本为权威（services 段捕获，见 E5 注释）；
# dsh-build 段 API 推断值仅用于插件清单匹配参考，不再作为 versions.json 来源
COPY --from=services /tmp/magpie-version.env /opt/devbox/magpie-version.env
# DSH CLI 全局包装入 nvm LTS node（与 dsh-build 的 node:lts 同为 v26.x，ABI 一致）：
# 动态解析 nvm node 目录，把 dsh-global 的 node_modules/bin 合并进去，保持 dsh 命令可用。
RUN set -eux; \
    NODE_ROOT="$(dirname "$(dirname "$(ls /opt/nvm/versions/node/*/bin/node | head -1)")")"; \
    cp -a /opt/dsh-global/node_modules/. "${NODE_ROOT}/lib/node_modules/"; \
    cp -a /opt/dsh-global/bin/. "${NODE_ROOT}/bin/"; \
    chmod +x "${NODE_ROOT}/bin"/dsh* 2>/dev/null || true; \
    rm -rf /opt/dsh-global; \
    . /opt/devbox/dsh-version.env; \
    . /opt/devbox/magpie-version.env; \
    MP_FINAL="${MAGPIE_RESOLVED}"; [ -n "${MP_FINAL}" ] || MP_FINAL="${MAGPIE_VERSION}"; \
    python3 -c 'import json,sys; d={"dsh_version":sys.argv[1],"node_version":sys.argv[2],"dsh_engine_node":sys.argv[3],"magpie_version":sys.argv[4],"built_at":sys.argv[5]}; open("/opt/devbox/versions.json","w").write(json.dumps(d,ensure_ascii=False,indent=2))' "${DSH_VERSION}" "${NODE_VERSION}" "${DSH_ENGINE_NODE:-}" "${MP_FINAL}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"; \
    cat /opt/devbox/versions.json; \
    echo "[final] DSH CLI 已装入 ${NODE_ROOT}（Magpie=${MP_FINAL}）"
# web-profile 插件模板（M10/D26）：dsh web 运行时用 web 档案（desktop 是 Electron 专属，web 版不读取），
# 首启由 entrypoint 播种到 ~/.dsh/profiles/web，插件面板即出现完整插件列表
# M19/T19.1 瘦身：web-profile 模板不再单独拷贝（省 ~627MB）——entrypoint 播种时
# 优先从已安装的 desktop 档案 cp -al 硬链接树生成 web 档案（同一文件系统零空间），无 desktop 才退化报错
COPY --from=toolchain-build /out/skel-magpie/ /etc/skel/.config/magpie/
COPY config/dsh/settings.yaml /etc/skel/.dsh/settings.yaml
RUN chmod +x /usr/local/bin/* 2>/dev/null || true \
 && ln -sf /usr/local/go/bin/go /usr/local/bin/go \
 && ln -sf /usr/local/go/bin/gofmt /usr/local/bin/gofmt
# ── 类别 F1b · Python lint/test 工具（来自 devtools 阶段，隔离 prefix） ──
COPY --from=devtools /opt/pytools/ /opt/pytools/

# ── 类别 F2 · 交互环境成品（Oh My Zsh / skel / vim-fast / tmuxs；Meslo 字体段已随 p10k 移除） ──
COPY --from=config /usr/share/oh-my-zsh /usr/share/oh-my-zsh
COPY --from=config /etc/skel/ /etc/skel/
COPY --from=config /usr/share/doc/fzf/examples/ /usr/share/doc/fzf/examples/
# T22.1：部署模板入镜像（install.sh 从镜像导出，脱离仓库使用）
COPY docker-compose.yml /opt/devbox/compose.yaml
COPY --from=vim-fast /root/.vimrc /etc/skel/.vimrc
COPY --from=vim-fast /root/.vim/ /etc/skel/.vim/
COPY config/tmux/tmuxs /usr/local/bin/tmuxs
# TD-009/T13.5：鼠标默认开启（oh-my-tmux 用户覆写层；useradd cp -a skel 落家目录）
COPY config/tmux/tmux.conf.local /etc/skel/.tmux.conf.local
# A5：镜像只装 fontconfig、无任何 TTF/OTF 字体（Meslo 段已移除），fc-cache 为空操作，去掉。
#     保留 tmuxs 可执行权限。
RUN chmod +x /usr/local/bin/tmuxs

# ── 类别 F3 · 服务成品（ttyd / filebrowser / Caddy / Tailscale / HomePage） ──
COPY --from=services /out/ /usr/local/bin/
COPY --from=homepage-src /app/ /opt/homepage/

# ── 类别 F4 · 配置与启动入口 ──
#    Caddyfile 使用含 VPN 路由（/vless /vws）的版本，VPN 已成为 devbox 内置能力
COPY config/vpn/Caddyfile /etc/devbox/caddy/Caddyfile
COPY config/homepage/ /opt/homepage/config/
# M11/D28：版本匹配工具入镜像（dev 用户可直接使用）
COPY tools/ /usr/local/share/devbox/tools/
# M17：还原/维护工具直接进 PATH（启动即用，无需全路径）
COPY tools/runtime/*.sh tools/build/*.sh tools/ops/*.sh /usr/local/bin/
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
# 方案 F：模块化入口——entrypoint.sh 顺序 source entrypoint.d/*.sh（只定义函数）
COPY entrypoint.d/ /usr/local/bin/entrypoint.d/
RUN chmod +x /usr/local/bin/entrypoint.sh /usr/local/bin/entrypoint.d/*.sh \
      /usr/local/bin/ttyd /usr/local/bin/filebrowser \
      /usr/local/bin/caddy /usr/local/bin/tailscale /usr/local/bin/tailscaled /usr/local/bin/auth-gate \
 && mkdir -p /home/dev/data /run/devbox \
 && chmod 755 /home/dev/data

# ── 类别 F5 · 浏览器自动化依赖（系统库 + Google Chrome 官方 deb；无 snap 依赖） ──
RUN . "${NVM_DIR}/nvm.sh" && nvm use default >/dev/null \
 && npx -y playwright@1.49.1 install-deps chromium-headless-shell \
 && curl -fsSL https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb -o /tmp/chrome.deb \
 && apt-get install -y /tmp/chrome.deb \
 && rm -f /tmp/chrome.deb \
 && npm cache clean --force >/dev/null 2>&1 || true \
 && apt-get clean && rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb

# HomePage 端口与监听
ENV HOMEPAGE_PORT=3000

EXPOSE 22 8080
# M19/T19.1：交付态 apt 索引最新（容器内直接 apt install 免 update）；.deb 缓存清空不占体积
RUN apt-get update && apt-get clean && rm -rf /var/cache/apt/archives/*.deb

# M24：冒烟测试随镜像分发（任何环境 docker exec 即测，31 项 PASS/FAIL）
# A1：整目录拷贝，保留 smoke.bats 与宿主侧 run-tests.sh 既有落位（G3 重复 COPY 已删）
COPY tests/ /usr/local/share/devbox/tests/

# ENTRYPOINT 由下方「VPN 叠加」段统一设置（方案 F：单一 entrypoint.sh + entrypoint.d/ 模块）

# -----------------------------------------------------------------------------
# Stage 5: VPN 叠加（单一正式 target = final；deploy 叠加层已退役）
#   G3 维护脚本/测试：由 F4（tools）与 M24（tests）整目录提供，此处不重复。
#   · Xray 静态二进制（多阶段 COPY，零编译依赖）
#   · render-config：启动时按 config/manifest.yaml 把 values 渲染落位
#   · 镜像内置 config/{manifest.yaml,values.default.yaml,vpn/,devbox/}：
#     未挂载配置时用默认值渲染，VPN 开箱可用；挂载 /run/wb-config 时以挂载值覆盖
#   · 配置本身不 COPY 进镜像（values.yaml 含凭证，仅 values.default.yaml 为空壳默认）
# -----------------------------------------------------------------------------
# ── 类别 G1 · VPN 核心二进制（Xray / render-config / 入口脚本） ──
COPY --from=xray-src /usr/local/bin/xray /usr/local/bin/xray
COPY scripts/render-config/bin/render-config /usr/local/bin/render-config
# 方案 F：entrypoint-vpn.sh 已合并为 entrypoint.d/05-vpn.sh（见 F4 段 COPY entrypoint.d/），不再单独 COPY
# ── 类别 G2 · 内置配置默认值（manifest / values.default / vpn / devbox 模板） ──
COPY config/manifest.yaml config/values.default.yaml /opt/devbox/config/
COPY config/vpn/ /opt/devbox/config/vpn/
COPY config/devbox/ /opt/devbox/config/devbox/
# manifest 合并后含 disabled 的 portal-credentials 项；check 阶段仍校验其模板存在，
# 故把模板副本一并 COPY（apply 时因 disabled 跳过，不在容器内落 credentials.json）。
COPY config/templates/ /opt/devbox/config/templates/
# WP-004 §3：场景 profile（workbuddy/local）随镜像分发，供开关默认值与 B10.3 自检
COPY config/profiles/ /opt/devbox/config/profiles/
# ── 类别 G3 · 维护脚本 + 冒烟测试 ──
# A1：final 段 tools/tests 已在 F4（544/546）与 M24（571）整目录拷贝，此处不再重复。
#     两次 COPY 之间无层修改 tools/tests，重复只会产生 whiteout 与冗余层。
#     deploy overlay target 已移除，无第二处拷贝。
RUN chmod 0755 /usr/local/bin/xray /usr/local/bin/render-config \
 && chmod +x /usr/local/bin/*.sh /usr/local/bin/entrypoint.d/*.sh 2>/dev/null || true \
 && mkdir -p /etc/devbox/xray /etc/devbox/caddy /run/devbox /run/wb-config /home/dev/.config/devbox /home/dev/.ssh \
 && chown -R dev:dev /home/dev/.config/devbox /home/dev/.ssh 2>/dev/null || true
# W8-3/W8-4：构建末尾缓存清理（不影响运行；pip 安装已 --no-cache-dir，收益有限但无害）
RUN rm -rf /root/.cache/node-gyp /home/dev/.cache/node-gyp 2>/dev/null || true \
 && npm cache clean --force >/dev/null 2>&1 || true \
 && pip3 cache purge >/dev/null 2>&1 || true

ENV ENABLE_VPN=0 \
    VLESS_PORT=10000 \
    VLESS_WS_PORT=10001 \
    DEVBOX_CONFIG_DIR=/opt/devbox/config \
    WB_CONFIG_DIR=/run/wb-config

EXPOSE 10000 10001
# 方案 F：单一入口；渲染+Xray 逻辑已合并进 entrypoint.d/05-vpn.sh
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
