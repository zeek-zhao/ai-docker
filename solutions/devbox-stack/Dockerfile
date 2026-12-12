#!/usr/bin/env bash
# =============================================================================
# Dockerfile —— devbox-stack kit 镜像（v0.4 IMG-LAYER-002 · E2-A3）
# 唯一部署形态的编排套件：manifest + 方案材料引用 + config/deploy 两阶段 + Stack 页
# 构建（CI/213）：docker build -f solutions/devbox-stack/Dockerfile -t devbox-stack:kit .
#   （构建上下文 = 仓库根；只 COPY 编排所需，不复制方案实现代码）
# 用法：见 installer/config.sh、installer/deploy.sh 文件头
# =============================================================================
FROM docker:27-cli
RUN apk add --no-cache bash curl python3 py3-bcrypt py3-yaml openssl
COPY solutions/magpie-gw/docker-compose.yml /kit/solutions/magpie-gw/
COPY solutions/magpie-gw/caddy/ /kit/solutions/magpie-gw/caddy/
COPY solutions/magpie-gw/magpie/ /kit/solutions/magpie-gw/magpie/
COPY solutions/devbox-stack/manifest.yaml /kit/
COPY solutions/devbox-stack/installer/ /kit/installer/
COPY solutions/devbox-stack/stack-page/ /kit/stack-page/
RUN chmod +x /kit/installer/*.sh
WORKDIR /stack/work
ENTRYPOINT ["/kit/installer/entry.sh"]
