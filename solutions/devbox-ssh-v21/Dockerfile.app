# =============================================================================
# Dockerfile.app —— devbox-ssh-v21 部署面（IMG-V21 · 单层）
# FROM 既有 base 层（内容寻址 digest，layers.yaml BASE_LAYER_TAG）；
# 本层只叠加 v21 纯化部署面：唯一配置源加载、纯化入口、内嵌测试与公共库。
# 文档编号：IMG-V21-DF · 版本：v1.0 · 2026-12-13 · 维护人：zeek.zhao
# =============================================================================
ARG BASE_LAYER_TAG="ghcr.io/zeek-zhao/devbox:base"
FROM ${BASE_LAYER_TAG}

# ---- v21 纯化：移除 base 层遗留的 magpie/ts 运行时脚本与工具（文件层面双保险） ----
RUN rm -f /usr/local/share/devbox/tools/runtime/magpie-backup.sh \
          /usr/local/share/devbox/tools/runtime/magpie-restore.sh \
          /usr/local/share/devbox/tools/runtime/ts-cleanup.sh \
          /usr/local/share/devbox/tools/runtime/ts-extract-hosts.sh \
          /usr/local/share/devbox/tools/runtime/ts-serve.sh 2>/dev/null || true

# ---- v21 内容：config 模板 / 纯化入口 / lib（common 库内嵌） / tools/v21（init|fetch|push|verify） ----
COPY config/ /usr/local/share/devbox/config/
COPY entrypoint.sh /usr/local/bin/entrypoint
COPY entrypoint.d/ /usr/local/bin/entrypoint.d/
COPY lib/ /usr/local/share/devbox/lib/
COPY tools/ /usr/local/share/devbox/tools/
COPY tests/ /usr/local/share/devbox/tests/   # v21-M5：镜像内嵌验收集
RUN chmod +x /usr/local/bin/entrypoint /usr/local/share/devbox/tools/v21/* 2>/dev/null || true \
    && ln -sf /usr/local/share/devbox/tools/v21/verify /usr/local/bin/devbox-verify \
    && ln -sf /usr/local/share/devbox/tools/v21/init /usr/local/bin/devbox-init

# ---- 入口 ----
entrypoint ["/usr/local/bin/entrypoint"]
