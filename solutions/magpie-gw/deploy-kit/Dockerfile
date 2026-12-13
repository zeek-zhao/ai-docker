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
# apk 双源容错：国内网络优先 aliyun，失败回落官方（213 出海慢实测）
RUN sed -i 's|dl-cdn.alpinelinux.org|mirrors.aliyun.com|g' /etc/apk/repositories \
    && (apk add --no-cache bash curl python3 openssl git iproute2 jq \
    || (sed -i 's|mirrors.aliyun.com|dl-cdn.alpinelinux.org|g' /etc/apk/repositories && apk add --no-cache bash curl python3 openssl git iproute2 jq))   # bash/python3/openssl 为 install.sh 与 deploy-up 依赖；git 拉取快照；iproute2=ts-attach 脚本依赖（v20-P4·方案四，2026-12-13 批示）；gh 依 D7-4 归宿主


# 构建上下文 = solutions/magpie-gw（方案根）
# 构建上下文 = 仓库根（2026-12-13 批示：common 提升至仓库顶层，全方案共用）
COPY solutions/magpie-gw/docker-compose.yml /kit/
COPY solutions/magpie-gw/caddy/ /kit/caddy/
COPY solutions/magpie-gw/deploy/ /kit/deploy/
COPY solutions/magpie-gw/tools/ /kit/tools/
COPY solutions/magpie-gw/magpie/ /kit/magpie/
COPY solutions/magpie-gw/deploy-kit/installer/ /kit/installer/
COPY common/ /kit/common/
RUN chmod +x /kit/installer/*.sh /kit/deploy/*.sh /kit/tools/*.sh 2>/dev/null || true; chmod +x /kit/installer/install.sh   # v20-P4.2i：全量执行位兜底（验收 D9：quality-check 644 → Permission denied）
WORKDIR /work

# v20-P4 终修（2026-12-13）：ENTRYPOINT 固定为 bash，install 走 CMD——任何 docker run kit <cmd> 直达目标命令；
# 兼容官方 docker 与企业 wrapper（--entrypoint 语义不一致）的双环境根治方案
CMD ["bash", "/kit/installer/install.sh"]
