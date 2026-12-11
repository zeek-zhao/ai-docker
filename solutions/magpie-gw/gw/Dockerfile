# =============================================================================
# gw/Dockerfile —— magpie-gw 网关一体运行时镜像（IMG-LAYER-002 · E2-A1）
# 产出唯一镜像名 magpie-gw（第五轮反馈：magpie-gw-magpie-gh 命名取消）。
# 内容（规范 docs/01 §4.4/§4.4.2）：
#   · 基座 = magpie 副本（官方稳定版 + 插件烘焙，ghcr.io/zeek-zhao/magpie）
#   · git 身份网关：git 二进制 + 系统级 git 身份（build-arg 注入，禁止硬编码仓库内）
#   · D7-4：gh CLI 归宿主，不入镜像（2026-12-10 批示②的容器内 gh 预装随之废止）
#   · registry 扩展内嵌由 magpie 运行时承担（D7-1），无需额外安装步骤
# tag 三件套：gw-<short-hash>（不可变）/ gw-<yyyymmdd>-<hhmm>（滚动保留 3）/ gw（rolling 别名）
#           + 版本 tag gw-v<上游 magpie 版本>；由 magpie-gw-build.yml 推送。
# =============================================================================
ARG BASE_IMAGE="ghcr.io/zeek-zhao/magpie:stable"
FROM ${BASE_IMAGE}

USER root
ARG GIT_USER_NAME
ARG GIT_USER_EMAIL
ARG INSTALL_GH="false"          # D7-4：默认 false；仅本地离线部署可显式开
RUN set -eux; \
    if command -v apk >/dev/null 2>&1; then \
      apk add --no-cache git ca-certificates; \
      if [ "${INSTALL_GH}" = "true" ]; then apk add --no-cache gh || true; fi; \
    else \
      apt-get update -qq; \
      (apt-get install -y -qq --no-install-recommends git ca-certificates) || \
      (apt-get install -y -qq --no-install-recommends curl && \
       curl -fsSL --retry 4 https://github.com/cli/cli/releases/latest/download/gh_$(uname -m | sed s/x86_64/amd64/)_linux.tar.gz \
         | tar xz -C /tmp && install /tmp/gh_*/bin/gh /usr/local/bin/gh); \
      rm -rf /var/lib/apt/lists/*; \
    fi; \
    if [ -n "${GIT_USER_NAME:-}" ] && [ -n "${GIT_USER_EMAIL:-}" ]; then \
      git config --system user.name "${GIT_USER_NAME}"; \
      git config --system user.email "${GIT_USER_EMAIL}"; \
    fi
# CI 实锤（2026-12-11）：compose 以 user 1000:1000 运行，全新命名卷首次挂载继承镜像内
# /data 属主——镜像不预建 /data 时卷为 root:root，glue `mkdir /data/plugins` EACCES。
# 预建并归主 1000:1000，卷初始化即取该属主。
RUN mkdir -p /data && chown 1000:1000 /data
# 入口脚本显式烘焙（基座无关）：自研副本与官方上游均可用（官方上游无此脚本），
# 保证 D7 入口契约 /usr/local/bin/docker-entrypoint.sh 恒成立
COPY magpie/docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh
