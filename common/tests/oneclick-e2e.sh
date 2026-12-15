#!/usr/bin/env bash
# =============================================================================
# oneclick-e2e.sh —— 一键部署公共框架 dind 端到端（v22 阶段二）
# 落位：common/tests/（AGENTS.md §2.1「测试随库/方案目录，仓库根无测试文件」；
#       任务书 tests/ 路径差异已在执行记录列为待确认项）
#
# 用法：bash common/tests/oneclick-e2e.sh [方案ID]   # 默认 devbox-ssh
# 前置：宿主 docker 可用；缺 docker / dind 镜像不可得 / 无 privileged → SKIP（exit 0）。
# 流程（模拟形态 A「拉镜像即用」）：
#   1. 宿主构建测试 kit 镜像（docker:27-cli + bash/python3-yaml/openssl；
#      installer-lib+entry → /kit/common/deploy/，devbox-ssh deploy → /kit/deploy/）
#      与 busybox stub 业务镜像（模拟 devbox-ssh，healthcheck 缺工具不影响 Up）。
#   2. 起 docker:27-dind（privileged）→ docker save | dind docker load 种镜像。
#   3. 管道喂答案（全默认值一路回车）+ DEPLOY_NONINTERACTIVE=1 + DEPLOY_DIR=/work
#      + DEPLOY_IMAGE=<stub>（环境变量覆盖交互输入的契约口径）→ run kit。
#   4. 断言：/work/compose.yml 与 /work/.env 生成、.env 0600、
#      DEPLOY_ADMIN_PASSWORD 非空、compose.yml 引用 stub 镜像、docker ps 栈 running。
# 其余方案（devbox-ts/devbox-dsh/magpie-gw/mcp-gw）：<待镜像批次>，本脚本 SKIP。
# =============================================================================
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SID="${1:-devbox-ssh}"
DIND_NAME="oneclick-e2e-dind"
KIT_TAG="oneclick-kit-e2e:dev"
STUB_TAG="oneclick-stub-e2e:dev"
PASS=0
FAIL=0

log()  { printf '[e2e] %s\n' "$*"; }
ok()   { printf '[e2e][PASS] %s\n' "$*"; PASS=$((PASS + 1)); }
bad()  { printf '[e2e][FAIL] %s\n' "$*"; FAIL=$((FAIL + 1)); }
skip() { printf '[e2e][SKIP] %s\n' "$*"; exit 0; }
cleanup() {
    docker rm -f "$DIND_NAME" >/dev/null 2>&1 || true
    docker rmi "$KIT_TAG" "$STUB_TAG" >/dev/null 2>&1 || true
    [ -n "${TMP:-}" ] && rm -rf "$TMP"
}

# ── 环境预检（SKIP 口径：不报错）────────────────────────────────────────────
command -v docker >/dev/null 2>&1 || skip "宿主无 docker，跳过 dind e2e"
docker info >/dev/null 2>&1 || skip "宿主 docker daemon 不可用，跳过 dind e2e"
[ "$SID" = "devbox-ssh" ] || skip "方案 $SID：<待镜像批次>（本骨架仅实现 devbox-ssh 可跑样例）"
[ -f "$REPO_ROOT/solutions/devbox-ssh/deploy/questions.yaml" ] || skip "缺 devbox-ssh deploy 目录"

for img in docker:27-cli docker:27-dind busybox:latest; do
    docker image inspect "$img" >/dev/null 2>&1 || docker pull "$img" >/dev/null 2>&1 \
        || skip "镜像 $img 不可得（离线？），跳过 dind e2e"
done

TMP="$(mktemp -d)"
trap cleanup EXIT

# ── 1. 构建测试 kit 镜像（模拟形态 A 的 ghcr.io/.../<方案>:kit）──────────────
CTX="$TMP/kit-ctx"
mkdir -p "$CTX/common/deploy" "$CTX/deploy/templates"
cp "$REPO_ROOT/common/deploy/installer-lib.sh" "$REPO_ROOT/common/deploy/installer-entry.sh" "$CTX/common/deploy/"
cp "$REPO_ROOT/solutions/devbox-ssh/deploy/questions.yaml" "$CTX/deploy/"
cp "$REPO_ROOT/solutions/devbox-ssh/deploy/templates/env.tmpl" \
   "$REPO_ROOT/solutions/devbox-ssh/deploy/templates/compose.yml.tmpl" "$CTX/deploy/templates/"
cp "$REPO_ROOT/solutions/devbox-ssh/deploy/derive.sh" "$CTX/deploy/"
cat > "$CTX/Dockerfile" <<'EOF'
FROM docker:27-cli
RUN (sed -i 's|dl-cdn.alpinelinux.org|mirrors.aliyun.com|g' /etc/apk/repositories \
     && apk add --no-cache bash python3 py3-yaml openssl) \
    || (sed -i 's|mirrors.aliyun.com|dl-cdn.alpinelinux.org|g' /etc/apk/repositories \
     && apk add --no-cache bash python3 py3-yaml openssl)
COPY common/deploy/installer-lib.sh /kit/common/deploy/
COPY common/deploy/installer-entry.sh /kit/common/deploy/
COPY deploy/ /kit/deploy/
RUN chmod +x /kit/common/deploy/*.sh
WORKDIR /work
EOF
DOCKER_BUILDKIT=0 timeout 900 docker build -q -t "$KIT_TAG" "$CTX" >/dev/null 2>&1 \
    || skip "kit 镜像构建失败/超时（网络受限？），跳过 dind e2e"

STUB="$TMP/stub-ctx"
mkdir -p "$STUB"
# 模拟 devbox-ssh 业务镜像：提供模板要求的入口 /usr/local/bin/entrypoint（纯 busybox 内建命令，零网络）
cat > "$STUB/Dockerfile" <<'EOF'
FROM busybox:latest
RUN mkdir -p /usr/local/bin && printf '#!/bin/sh\nexec sleep 100000\n' > /usr/local/bin/entrypoint && chmod +x /usr/local/bin/entrypoint
CMD ["sleep", "100000"]
EOF
DOCKER_BUILDKIT=0 timeout 120 docker build -q -t "$STUB_TAG" "$STUB" >/dev/null 2>&1 || skip "stub 镜像构建失败，跳过 dind e2e"

# ── 2. 起 dind 并种入镜像 ───────────────────────────────────────────────────
docker rm -f "$DIND_NAME" >/dev/null 2>&1 || true
docker run -d --privileged --name "$DIND_NAME" docker:27-dind >/dev/null 2>&1 \
    || skip "无法启动 privileged dind（宿主不允许 privileged？），跳过 dind e2e"
din() { docker exec "$DIND_NAME" "$@"; }
din_ready=0
for _ in $(seq 1 30); do
    if din docker info >/dev/null 2>&1; then din_ready=1; break; fi
    sleep 2
done
[ "$din_ready" = "1" ] || skip "dind daemon 未就绪，跳过 dind e2e"
docker save "$KIT_TAG" "$STUB_TAG" | docker exec -i "$DIND_NAME" docker load >/dev/null 2>&1 \
    || skip "镜像 load 进 dind 失败，跳过 dind e2e"
log "dind 就绪，测试 kit 镜像与 stub 业务镜像已种入"

# ── 3. 拉镜像即用：管道喂答案（全默认一路回车）跑 kit ────────────────────────
# 管道喂 12 个换行（问卷共 10 项+余量）；DEPLOY_DIR/DEPLOY_IMAGE 为环境变量覆盖口径。
NEWLINES="$(printf '\n%.0s' $(seq 1 12))"
printf '%s' "$NEWLINES" | docker exec -i "$DIND_NAME" docker run -i --rm \
    -v /var/run/docker.sock:/var/run/docker.sock \
    -v /work:/work \
    -e DEPLOY_NONINTERACTIVE=1 \
    -e DEPLOY_DIR=/work \
    -e DEPLOY_IMAGE="$STUB_TAG" \
    "$KIT_TAG" \
    bash /kit/common/deploy/installer-entry.sh --solution-dir /kit/deploy \
    > "$TMP/run.log" 2>&1
RC=$?
tail -n 25 "$TMP/run.log" || true

# ── 4. 断言 ─────────────────────────────────────────────────────────────────
[ "$RC" -eq 0 ] && ok "kit 安装器退出码 0" || bad "kit 安装器退出码 $RC（见上方日志）"
din test -f /work/compose.yml && ok "compose.yml 已生成" || bad "compose.yml 未生成"
din test -f /work/.env && ok ".env 已生成" || bad ".env 未生成"
[ "$(din stat -c '%a' /work/.env 2>/dev/null)" = "600" ] && ok ".env 权限 0600" || bad ".env 权限非 0600"
din sh -c "grep -Eq '^DEPLOY_ADMIN_PASSWORD=..+' /work/.env" \
    && ok "DEPLOY_ADMIN_PASSWORD 已自动生成" || bad "DEPLOY_ADMIN_PASSWORD 未生成"
din grep -q "$STUB_TAG" /work/compose.yml \
    && ok "compose.yml 引用 DEPLOY_IMAGE 覆盖值" || bad "compose.yml 未引用 stub 镜像"
din sh -c "docker ps --filter name=devbox-ssh --filter status=running --format '{{.Names}}' | grep -q devbox-ssh" \
    && ok "docker ps 栈 running（devbox-ssh）" || bad "栈未 running"

echo ""
echo "[e2e] 结果：PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
