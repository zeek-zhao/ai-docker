# =============================================================================
# mcp-gw · 完全构建（单文件多阶段；不依赖任何旧镜像）
#   base     : Ubuntu 24.04 + tini/curl/jq/supervisor + 用户 mcp(10001)
#   runtime  : python3(venv/yaml) + Node22 + supergateway（stdio→streamableHttp 桥）
#   gerrit / atlassian / github / jenkins : 四站点（版本锁定，各层独立）
#   final    : 聚合四站 + Caddy + tools + 入口
# 版本锁与旧 mcp-suite 一致（继承验证过的组合）；网络下载全部带 retry（出海不稳）。
# =============================================================================
ARG USE_CN_MIRROR=0  # 默认官方源（CI 海外 runner 走 aliyun 会 TLS 失败）；213 本地构建显式传 --build-arg USE_CN_MIRROR=1

# ---------- base ----------
FROM ubuntu:24.04 AS base
ARG USE_CN_MIRROR
ENV DEBIAN_FRONTEND=noninteractive
RUN set -eux; \
    if [ "$USE_CN_MIRROR" = "1" ]; then \
      sed -i 's|http://archive.ubuntu.com/ubuntu|http://mirrors.aliyun.com/ubuntu|g; s|http://security.ubuntu.com/ubuntu|http://mirrors.aliyun.com/ubuntu|g' /etc/apt/sources.list.d/ubuntu.sources 2>/dev/null || true; \
    fi; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      tini curl jq ca-certificates git tzdata supervisor xz-utils caddy \
      python3 python3-venv python3-pip python3-yaml; \
    apt-get clean; rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*; \
    useradd -u 10001 -m -s /usr/sbin/nologin mcp

# ---------- runtime：Node22 + supergateway ----------
FROM base AS runtime
ARG USE_CN_MIRROR
ARG NODE_VERSION=22.24.0
ARG SUPERGATEWAY_VERSION=latest
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    case "${arch}" in amd64) na=x64 ;; arm64) na=arm64 ;; *) na="${arch}" ;; esac; \
    _nm="https://nodejs.org/dist"; if [ "$USE_CN_MIRROR" = "1" ]; then _nm="https://npmmirror.com/mirrors/node"; fi; \
    curl -fsSL --retry 4 --retry-delay 3 -o /tmp/node.tar.xz \
      "${_nm}/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${na}.tar.xz"; \
    tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1; \
    rm -f /tmp/node.tar.xz; \
    if [ "$USE_CN_MIRROR" = "1" ]; then npm config set --global registry https://registry.npmmirror.com; fi; \
    npm install -g --no-audit --no-fund --fetch-retries=4 "supergateway@${SUPERGATEWAY_VERSION}"; \
    npm cache clean --force; rm -rf /root/.npm /tmp/*; \
    node --version; supergateway --help 2>&1 | head -1

# ---------- gerrit（独立 venv，锁 gerrit-mcp-server 1.0.8 + mcp 1.30.0）----------
FROM runtime AS gerrit
ARG USE_CN_MIRROR
ARG GERRIT_MCP_VERSION=1.0.8
ARG MCP_PY_VERSION=1.30.0
COPY sites/gerrit/launcher.py /opt/mcp/gerrit/launcher.py
RUN set -eux; \
    if [ "$USE_CN_MIRROR" = "1" ]; then printf '[global]\nindex-url = https://mirrors.aliyun.com/pypi/simple/\n' > /etc/pip.conf; fi; \
    python3 -m venv /opt/mcp/gerrit/venv; \
    /opt/mcp/gerrit/venv/bin/pip install --no-cache-dir --retries 4 \
      "gerrit-mcp-server==${GERRIT_MCP_VERSION}" "mcp==${MCP_PY_VERSION}"; \
    find /opt/mcp/gerrit -name '__pycache__' -type d -prune -exec rm -rf {} +; \
    find /opt/mcp/gerrit -name '*.pyc' -delete; \
    chown -R 10001:10001 /opt/mcp/gerrit

# ---------- atlassian（独立 venv，锁 mcp-atlassian 0.23.1）----------
FROM runtime AS atlassian
ARG USE_CN_MIRROR
ARG MCP_ATLASSIAN_VERSION=0.23.1
COPY sites/atlassian/launcher.py /opt/mcp/atlassian/launcher.py
RUN set -eux; \
    if [ "$USE_CN_MIRROR" = "1" ]; then printf '[global]\nindex-url = https://mirrors.aliyun.com/pypi/simple/\n' > /etc/pip.conf; fi; \
    python3 -m venv /opt/mcp/atlassian/venv; \
    /opt/mcp/atlassian/venv/bin/pip install --no-cache-dir --retries 4 \
      "mcp-atlassian==${MCP_ATLASSIAN_VERSION}"; \
    find /opt/mcp/atlassian -name '__pycache__' -type d -prune -exec rm -rf {} +; \
    find /opt/mcp/atlassian -name '*.pyc' -delete; \
    chown -R 10001:10001 /opt/mcp/atlassian

# ---------- github（官方二进制，SHA256 校验）----------
FROM runtime AS github
ARG GITHUB_MCP_VERSION=v2.1.0
COPY sites/github/launcher.mjs /opt/mcp/github/launcher.mjs
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in amd64) asset=x86_64 ;; arm64) asset=arm64 ;; *) echo "unsupported arch $arch"; exit 2 ;; esac; \
    base="https://github.com/github/github-mcp-server/releases/download/${GITHUB_MCP_VERSION}"; \
    curl -fsSL --retry 4 --retry-delay 3 -o "/tmp/github-mcp-server_Linux_${asset}.tar.gz" "$base/github-mcp-server_Linux_${asset}.tar.gz"; \
    curl -fsSL --retry 4 --retry-delay 3 -o /tmp/checksums.txt "$base/github-mcp-server_${GITHUB_MCP_VERSION#v}_checksums.txt"; \
    grep "github-mcp-server_Linux_${asset}.tar.gz" /tmp/checksums.txt | (cd /tmp && sha256sum -c -); \
    mkdir -p /opt/mcp/github/bin /opt/mcp/github/var/tmp; \
    tar -xzf "/tmp/github-mcp-server_Linux_${asset}.tar.gz" -C /opt/mcp/github/bin github-mcp-server; \
    chmod +x /opt/mcp/github/bin/github-mcp-server; \
    rm -f /tmp/github-mcp-server_Linux_${asset}.tar.gz /tmp/checksums.txt; \
    chown -R 10001:10001 /opt/mcp/github

# ---------- jenkins（node_modules，npm 版本参数化）----------
FROM runtime AS jenkins
ARG USE_CN_MIRROR
ARG JENKINS_MCP_VERSION=1.0.3
COPY sites/jenkins/launcher.mjs /opt/mcp/jenkins/launcher.mjs
RUN set -eux; \
    mkdir -p /opt/mcp/jenkins; cd /opt/mcp/jenkins; \
    npm init -y >/dev/null; \
    npm install --omit=dev --no-audit --no-fund --fetch-retries=4 "jenkins-mcp-server@${JENKINS_MCP_VERSION}"; \
    npm cache clean --force; rm -rf /root/.npm /tmp/*; \
    chown -R 10001:10001 /opt/mcp/jenkins

# ---------- final：聚合 ----------
FROM runtime AS final
COPY --from=gerrit    /opt/mcp/gerrit    /opt/mcp/gerrit
COPY --from=atlassian /opt/mcp/atlassian /opt/mcp/atlassian
COPY --from=github    /opt/mcp/github    /opt/mcp/github
COPY --from=jenkins   /opt/mcp/jenkins   /opt/mcp/jenkins
COPY tools/ /opt/mcp-gw/tools/
RUN ln -sf /opt/mcp-gw/tools/runtime/verify.sh /usr/local/bin/verify && chmod 0755 /opt/mcp-gw/tools/runtime/verify.sh
COPY entrypoint.sh /opt/mcp-gw/entrypoint.sh
COPY config/mcp-gw.example.yaml /opt/mcp-gw/config/mcp-gw.example.yaml
RUN set -eux; \
    chmod +x /opt/mcp-gw/entrypoint.sh; \
    find /opt/mcp-gw/tools -type f \( -name '*.sh' -o -name '*.py' \) -exec chmod 0755 {} +; \
    mkdir -p /run/mcp-gw/rendered /run/config /var/log/mcp-gw /var/lib/caddy; \
    chown -R 10001:10001 /opt/mcp /opt/mcp-gw /run/mcp-gw /run/config /var/log/mcp-gw /var/lib/caddy; \
    printf 'ok\n' > /opt/mcp-gw/.built
USER 10001
EXPOSE 8888
STOPSIGNAL SIGTERM
ENTRYPOINT ["/usr/bin/tini", "--", "/opt/mcp-gw/entrypoint.sh"]
