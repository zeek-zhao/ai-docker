#!/usr/bin/env bash
# =============================================================================
# oneclick-e2e.sh —— 一键部署公共框架 dind 端到端（v22 阶段二）
# 落位：common/tests/（AGENTS.md §2.1「测试随库/方案目录，仓库根无测试文件」；
#       任务书 tests/ 路径差异已在执行记录列为待确认项）
#
# 用法：bash common/tests/oneclick-e2e.sh [devbox-ssh|devbox-gw]   # 默认 devbox-ssh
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
# 方案覆盖（GW-4 扩展）：devbox-ssh（拉镜像即用样例）+ devbox-gw fresh
#   （多方案 kit 布局 /kit/solutions/<id> + install.sh 统一入口 + MODE_* 两步渲染 +
#   proxies.yaml 落位 + standalone 端口发布 + TS=0 derive；dind 不可用 → SKIP exit 0）。
# 其余方案（devbox-dsh/magpie-gw/mcp-gw）：<待镜像批次>，本脚本 SKIP。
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
case "$SID" in
    devbox-ssh) ;;                                    # GW-3 样例：拉镜像即用形态
    devbox-gw)  ;;                                    # GW-4 新增：fresh 安装（standalone/TS=0）
    *)          skip "方案 $SID：<待镜像批次>（骨架支持 devbox-ssh / devbox-gw）" ;;
esac
[ -f "$REPO_ROOT/solutions/$SID/deploy/questions.yaml" ] || skip "缺 $SID deploy 目录"

for img in docker:27-cli docker:27-dind busybox:latest; do
    docker image inspect "$img" >/dev/null 2>&1 || timeout 45 docker pull "$img" >/dev/null 2>&1 \
        || skip "镜像 $img 不可得（离线/拉取挂起？），跳过 dind e2e"
done

TMP="$(mktemp -d)"
trap cleanup EXIT

# ── 1. 构建测试 kit 镜像（模拟形态 A 的 ghcr.io/.../<方案>:kit）──────────────
CTX="$TMP/kit-ctx"
# devbox-gw：多方案 kit 布局（deploy-kit 同构：/kit/solutions/<id>/deploy + /kit/common/deploy）
#   —— install.sh 布局探测②按此落位；仅拷贝 devbox-gw 一个方案目录 → 候选唯一自动选定。
mkdir -p "$CTX/common/deploy" "$CTX/solutions/devbox-gw/deploy/templates"
cp "$REPO_ROOT/common/deploy/installer-lib.sh" \
   "$REPO_ROOT/common/deploy/installer-entry.sh" \
   "$REPO_ROOT/common/deploy/install.sh" "$CTX/common/deploy/"
cp "$REPO_ROOT/solutions/devbox-gw/deploy/questions.yaml" \
   "$REPO_ROOT/solutions/devbox-gw/deploy/derive.sh" \
   "$REPO_ROOT/solutions/devbox-gw/deploy/proxies.yaml" "$CTX/solutions/devbox-gw/deploy/"
cp "$REPO_ROOT/solutions/devbox-gw/deploy/templates/env.tmpl" \
   "$REPO_ROOT/solutions/devbox-gw/deploy/templates/compose.yml.tmpl" \
   "$CTX/solutions/devbox-gw/deploy/templates/"
mkdir -p "$CTX/solutions/devbox-ssh/deploy/templates"
cp "$REPO_ROOT/solutions/devbox-ssh/deploy/questions.yaml" \
   "$REPO_ROOT/solutions/devbox-ssh/deploy/derive.sh" \
   "$REPO_ROOT/solutions/devbox-ssh/deploy/verify.sh" "$CTX/solutions/devbox-ssh/deploy/"
cp "$REPO_ROOT/solutions/devbox-ssh/deploy/templates/env.tmpl" \
   "$REPO_ROOT/solutions/devbox-ssh/deploy/templates/compose.yml.tmpl" \
   "$CTX/solutions/devbox-ssh/deploy/templates/"
cat > "$CTX/Dockerfile" <<'EOF'
FROM docker:27-cli
RUN (sed -i 's|dl-cdn.alpinelinux.org|mirrors.aliyun.com|g' /etc/apk/repositories \
     && apk add --no-cache bash python3 py3-yaml openssl) \
    || (sed -i 's|mirrors.aliyun.com|dl-cdn.alpinelinux.org|g' /etc/apk/repositories \
     && apk add --no-cache bash python3 py3-yaml openssl)
COPY common/deploy/installer-lib.sh /kit/common/deploy/
COPY common/deploy/installer-entry.sh /kit/common/deploy/
COPY common/deploy/install.sh /kit/common/deploy/
COPY solutions/ /kit/solutions/
RUN find /kit -name "*.sh" -exec chmod +x {} +
WORKDIR /work
EOF
DOCKER_BUILDKIT=0 timeout 900 docker build -q -t "$KIT_TAG" "$CTX" >/dev/null 2>&1 \
    || skip "kit 镜像构建失败/超时（网络受限？），跳过 dind e2e"

STUB="$TMP/stub-ctx"
mkdir -p "$STUB"
if [ "$SID" = "devbox-ssh" ]; then
    # 模拟 devbox-ssh 业务镜像：提供模板要求的入口（纯 busybox 内建命令，零网络）
    cat > "$STUB/Dockerfile" <<EOF
FROM busybox:latest
RUN mkdir -p /usr/local/bin && printf '#!/bin/sh\nexec sleep 100000\n' > /usr/local/bin/entrypoint && chmod +x /usr/local/bin/entrypoint
RUN mkdir -p /usr/local/share/devbox/tools/v21 && printf '#!/bin/sh\necho stub-verify-ok\n' > /usr/local/share/devbox/tools/v21/verify && chmod +x /usr/local/share/devbox/tools/v21/verify
CMD ["sleep", "100000"]
EOF
else
    # devbox-gw 模拟镜像：compose 未声明 command → 镜像 CMD 即入口；单容器长驻即可
    printf 'FROM busybox:latest\nCMD ["sleep", "100000"]\n' > "$STUB/Dockerfile"
fi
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

# ── 3. fresh 安装：管道喂答案（全默认回车）+ DEPLOY_* 环境覆盖跑 kit ────────
NEWLINES="$(printf '\n%.0s' $(seq 1 16))"
if [ "$SID" = "devbox-ssh" ]; then
    printf '%s' "$NEWLINES" | docker exec -i "$DIND_NAME" docker run -i --rm \
        -v /var/run/docker.sock:/var/run/docker.sock \
        -v /work:/work \
        -e DEPLOY_NONINTERACTIVE=1 \
        -e DEPLOY_DIR=/work \
        -e DEPLOY_IMAGE="$STUB_TAG" \
        "$KIT_TAG" \
        bash /kit/common/deploy/install.sh --scheme devbox-ssh \
        > "$TMP/run.log" 2>&1
else
    # devbox-gw fresh：standalone（免上游容器依赖）+ TS=0（免 tailscale 凭据/探活）；
    # DEPLOY_MODE/DEPLOY_ENABLE_TAILSCALE 为环境覆盖问卷口径；--scheme 显式指定方案。
    printf '%s' "$NEWLINES" | docker exec -i "$DIND_NAME" docker run -i --rm \
        -v /var/run/docker.sock:/var/run/docker.sock \
        -v /work:/work \
        -e DEPLOY_NONINTERACTIVE=1 \
        -e DEPLOY_DIR=/work/gw \
        -e DEPLOY_IMAGE="$STUB_TAG" \
        -e DEPLOY_MODE=standalone \
        -e DEPLOY_ENABLE_TAILSCALE=0 \
        "$KIT_TAG" \
        bash /kit/common/deploy/install.sh --scheme devbox-gw \
        > "$TMP/run.log" 2>&1
fi
RC=$?
tail -n 25 "$TMP/run.log" || true

# ── 4. 断言 ─────────────────────────────────────────────────────────────────
if [ "$SID" = "devbox-ssh" ]; then
    # （GW-3 原断言照旧）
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
else
    # devbox-gw fresh 断言：产物、MODE 渲染、proxies 落位、栈 running
    [ "$RC" -eq 0 ] && ok "install.sh 退出码 0" || bad "install.sh 退出码 $RC（见上方日志）"
    din test -f /work/gw/compose.yml && ok "compose.yml 已生成" || bad "compose.yml 未生成"
    din test -f /work/gw/.env && ok ".env 已生成" || bad ".env 未生成"
    [ "$(din stat -c '%a' /work/gw/.env 2>/dev/null)" = "600" ] && ok ".env 权限 0600" || bad ".env 权限非 0600"
    din test -f /work/gw/proxies.yaml && ok "proxies.yaml 已落位" || bad "proxies.yaml 未落位"
    # dind 内无 python3/pyyaml：借 dind 内的 kit 镜像校验（/work 卷在 dind 内）
    docker exec "$DIND_NAME" docker run --rm -v /work:/work:ro "$KIT_TAG" python3 -c 'import yaml; yaml.safe_load(open("/work/gw/proxies.yaml"))' \
        && ok "proxies.yaml 可解析" || bad "proxies.yaml 不可解析"
    # 锚定标记行本身（^[\t ]*# >>>/<<< MODE_xxx$），勿误中 compose 头注说明行
    din sh -c "grep -Eq '^[ \t]*# (>>>|<<<) MODE_[A-Z0-9_]+[ \t]*$' /work/gw/compose.yml" \
        && bad "MODE_STANDALONE 标记行残留" || ok "MODE_* 标记行已剔除（两步渲染②）"
    din sh -c "grep -q network_mode /work/gw/compose.yml" \
        && bad "standalone 残留 network_mode（sidecar 分支未剔净）" || ok "standalone 无 network_mode"
    din sh -c "grep -q '8000:8000' /work/gw/compose.yml" \
        && ok "standalone 端口发布（DEPLOY_WEB_PORT=8000）" || bad "standalone 未发布端口"
    din sh -c "grep -q DEPLOY_TS_AUTHKEY /work/gw/compose.yml" \
        && ok "TS_AUTHKEY 保留 compose 插值形态（不入渲染产物）" || bad "TS_AUTHKEY 插值形态丢失"
    din sh -c "grep -Eq '^DEPLOY_ENABLE_TS_SERVE=0' /work/gw/.env" \
        && ok "TS=0 derive 落 .env（ENABLE_TS_SERVE=0）" || bad "ENABLE_TS_SERVE 未落 0"
    din sh -c "docker ps --filter name=-gw --filter status=running --format '{{.Names}}' | grep -q -- -gw" \
        && ok "docker ps 栈 running（gw 容器）" || bad "gw 栈未 running"
fi

echo ""
echo "[e2e] 结果：PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
