# =============================================================================
# devbox-ssh deploy-kit —— 一键部署套件镜像（v21 · 2026-12-13 批示）
# 用法（宿主机任意目录）：
#   docker run -it --rm --network host --pull always \
#     -v /var/run/docker.sock:/var/run/docker.sock \
#     -v "$PWD":/work \
#     -e DEVBOX_UID="$(id -u)" -e DEVBOX_GID="$(id -g)" \
#     -e GH_TOKEN \
#     ghcr.io/zeek-zhao/devbox-ssh:kit
# 镜像内自动执行 installer/install.sh：交互配置 → 生成配置 → compose 拉起 → verify
# 关键机制：install.sh 经 docker inspect 自探挂载源宿主真实路径，产物 bind 挂载
#           按「宿主绝对路径」渲染——任意 $PWD 形态都正确（根治 gw kit /work 同路径侥幸）。
# =============================================================================
FROM docker:27-cli
# apk 双源容错：国内网络优先 aliyun，失败回落官方（213 出海慢实测）
RUN sed -i 's|dl-cdn.alpinelinux.org|mirrors.aliyun.com|g' /etc/apk/repositories \
    && (apk add --no-cache bash curl python3 py3-yaml openssl git jq iproute2 \
    || (sed -i 's|mirrors.aliyun.com|dl-cdn.alpinelinux.org|g' /etc/apk/repositories && apk add --no-cache bash curl python3 py3-yaml openssl git jq iproute2))   # bash/python3+py3-yaml=install.sh 依赖；git=备份仓 fetch/push；iproute2=init 站点 IP 探测

# 构建上下文 = 仓库根（COPY common/ 需要）
COPY solutions/devbox-ssh/docker-compose.yml /kit/
COPY solutions/devbox-ssh/config/ /kit/config/
COPY solutions/devbox-ssh/tools/ /kit/tools/
COPY solutions/devbox-ssh/lib/ /kit/lib/
COPY solutions/devbox-ssh/entrypoint.d/ /kit/entrypoint.d/
COPY solutions/devbox-ssh/tests/ /kit/tests/
COPY solutions/devbox-ssh/deploy-kit/installer/ /kit/installer/
COPY common/ /kit/common/
RUN chmod +x /kit/installer/install.sh /kit/tools/v21/*.sh /kit/lib/*.sh 2>/dev/null || true; chmod +x /kit/installer/install.sh
WORKDIR /work

# v20-P4 终修同款（gw kit v3）：ENTRYPOINT 固定 bash，install 走 CMD——
# docker run kit <cmd> 直达目标命令；兼容企业 wrapper 的 --entrypoint 语义差异
ENTRYPOINT ["bash"]
CMD ["/kit/installer/install.sh"]
