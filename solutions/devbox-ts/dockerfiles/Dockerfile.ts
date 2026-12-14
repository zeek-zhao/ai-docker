# =============================================================================
# Dockerfile.ts —— devbox-ts 镜像（SP-DVBOX-004 §2/§6 · IMG-LAYER-002）
#   FROM devbox-ssh ssh 内容层（digest 固定，经 SSH_IMAGE_REF 注入——共享引擎 from_external）
#   差量：Tailscale 二进制 + sidecar 入口 + serve 配置 + 工具脚本（镜像自包含，部署免 bind）
#   主容器检测钩子（70-tailscale.sh）随上游 ssh 层继承，无需重复 COPY。
# =============================================================================
ARG SSH_IMAGE_REF
FROM ${SSH_IMAGE_REF}
ARG TAILSCALE_VERSION=1.106.4
USER root
# Tailscale 官方 stable 二进制（213 出海不稳：4 次重试，失败即败）
RUN set -eux; \
    url="https://pkgs.tailscale.com/stable/tailscale_${TAILSCALE_VERSION}_amd64.tgz"; \
    for i in 1 2 3 4; do \
      curl -fsSL --retry 2 --connect-timeout 20 -o /tmp/ts.tgz "$url" && break || \
      { [ "$i" = 4 ] && exit 1 || sleep $((i * 5)); }; \
    done; \
    tar -xzf /tmp/ts.tgz -C /tmp; ls /tmp/tailscale_${TAILSCALE_VERSION}_amd64/; \
    install -m 0755 "/tmp/tailscale_${TAILSCALE_VERSION}_amd64/tailscale" /usr/local/bin/tailscale; \
    install -m 0755 "/tmp/tailscale_${TAILSCALE_VERSION}_amd64/tailscaled" /usr/local/bin/tailscaled; \
    rm -rf /tmp/ts.tgz "/tmp/tailscale_${TAILSCALE_VERSION}_amd64"; \
    tailscale version
# sidecar 入口 + serve 配置 + 工具脚本 + common/ts 技术库（TS-04：唯一实现随镜像分发）
COPY dockerfiles/ts-entrypoint.sh /usr/local/bin/ts-entrypoint.sh
COPY config/ts-serve.json /opt/devbox/ts/config/ts-serve.json
COPY tools/runtime/ts-cleanup.sh /usr/local/share/devbox/tools/runtime/ts-cleanup.sh
# TS-04（2026-12-15 拍板 构建期 COPY）：common/ts 技术库整体进镜像（唯一实现，GAP-06 双轨并轨）；
# 仓库侧 build.sh 已将其镜像至 layered/context/common-ts/（构建上下文相对路径）
COPY context/common-ts/ /opt/devbox/common/ts/
# KEY-03（2026-12-15）：凭证通道库进镜像（入口/ts-cleanup 运行期 source；
# 仓库侧 build.sh 已将其镜像至 layered/context/credentials/）
COPY context/credentials/credentials.sh /opt/devbox/common/config/credentials.sh
RUN chmod 755 /usr/local/bin/ts-entrypoint.sh \
              /usr/local/share/devbox/tools/runtime/ts-cleanup.sh \
              /opt/devbox/common/ts/*.sh /opt/devbox/common/ts/ts-cli \
    && chmod 644 /opt/devbox/ts/config/ts-serve.json \
    && ln -sf /opt/devbox/common/ts/extract-hosts.sh /usr/local/share/devbox/tools/runtime/ts-extract-hosts.sh
# 运行期 PATH：镜像内可直接按名调用 ts-cli / extract-hosts.sh（副本固定路径 /opt/devbox/common/ts）
ENV PATH="/opt/devbox/common/ts:${PATH}"
ENTRYPOINT ["/usr/local/bin/ts-entrypoint.sh"]
