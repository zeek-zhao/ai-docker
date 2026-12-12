# =============================================================================
# magpie-gw-deploy-kit —— 交互式一键部署套件镜像（v3 · 2026-12-10 批示）
# 用法（宿主机）：
#   docker run -it --rm \
#     -v /var/run/docker.sock:/var/run/docker.sock \
#     -v <目标目录>:/work \
#     ghcr.io/zeek-zhao/magpie-gw-deploy-kit:<tag>
# 镜像内自动执行 installer/install.sh：交互配置 → 生成配置/样例 → compose 拉起
# =============================================================================
FROM docker:27-cli
RUN apk add --no-cache bash curl python3 openssl git   # v20-P3：git 进 kit（部署期拉取快照）；gh 依 D7-4 归宿主，不入镜像
# 构建上下文 = solutions/magpie-gw（方案根）
COPY docker-compose.yml /kit/
COPY caddy/ /kit/caddy/
COPY deploy/ /kit/deploy/
COPY tools/ /kit/tools/
COPY magpie/ /kit/magpie/
COPY deploy-kit/installer/ /kit/installer/
RUN chmod +x /kit/installer/install.sh
WORKDIR /work
ENTRYPOINT ["/kit/installer/install.sh"]
