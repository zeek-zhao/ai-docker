#!/usr/bin/env bash
# =============================================================================
# oneclick-e2e.sh — dind 内 install.sh 一键部署端到端验收（全离线 fixture，GW-5）
#
# 用法：
#   oneclick-e2e.sh devbox-gw       # gw upgrade + rollback 两场景连跑
#   oneclick-e2e.sh devbox-ssh      # ssh upgrade + svc 三动作场景
#   oneclick-e2e.sh mcp-gw          # 三步问卷 × svc × selftest 场景（v24 SV-1~3）
#   oneclick-e2e.sh all             # 全部场景
#
# SKIP 口径（沿用既有约定，不误报失败）：宿主无 docker / daemon 不可用 /
#   无 --privileged / docker:27-cli 或 busybox 基础镜像不可得。
#
# 架构：宿主只做编排 → privileged docker:27-dind → dind 内启动 kit 容器
#   （oneclick-e2e-kit，挂 dind 的 /work 与 docker.sock）→ install.sh 全程在
#   kit 容器内执行（bash/python3 由 kit 提供），栈跑在 dind daemon 上。
#
# GW-5 场景与断言：
#   devbox-gw-upgrade：fresh → 改部署目录 proxies.yaml（注释 mcp-gw 条目）→
#     --upgrade（env 驱动，幂等菜单 [U] 的非交互等价路径）→ 断言 compose 重组、
#     渲染产物 Caddyfile 中 mcp-gw 条目消失（编辑生效）、数据卷名+创建时间戳不变、
#     installer-snapshots/<ts>/{digest,env.hash,...} 结构成立；
#   devbox-gw-rollback：升级后 --rollback → 断言 .env 与快照 env.bak 一致、
#     proxies 渲染产物恢复含 mcp-gw 条目、容器重组且数据卷未动；
#   devbox-ssh-upgrade：fresh（8020，避开 gw 场景 8000）→ 改 .env 端口 8020→8021 →
#     --upgrade →
#     断言 compose/渲染端口变化、快照结构与升级前 .env 哈希一致；
#     末尾 svc 三动作断言（status/test/help + svc.d 插件覆盖，v24 SV-3）。
#   mcp-gw-survey：三步问卷 env 注入（双类型×2 实例；PORT_* 不注入→断言引擎
#     9101 起跨类型自动递增）→ install → 断言 config.yaml services 段结构
#     （实例/端口/凭证落位/用例内嵌，0600）、services.yaml 派生存在、首轮自检
#     results.json 九键契约、svc help mcpgw 实例清单（config.yaml 经 mcpgw
#     插件展开）、svc mcpgw test --level L1 可执行（upgrade 闭环归 SV-4）。
# =============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  [PASS] $*"; }
bad() { FAIL=$((FAIL+1)); echo "  [FAIL] $*"; }
chk() { [ "$2" = "1" ] && ok "$1" || bad "$1"; }
note() { echo "  [note] $*"; }
# 观察项（warn 级）：登记事实，不判场景失败（如升级重渲染覆盖操作者编辑——安装器既定行为）
warn() { [ "$2" = "1" ] && ok "$1" || echo "  [WARN] $1（观察项，不判失败）"; }

need_cmd() { command -v "$1" >/dev/null 2>&1 || { echo "SKIP: 缺 $1，无法运行 dind e2e"; exit 0; }; }
need_cmd docker
docker info >/dev/null 2>&1 || { echo "SKIP: docker daemon 不可用"; exit 0; }

DIND_IMAGE="${DIND_IMAGE:-docker:27-dind}"
DIND_NAME="oneclick-e2e-dind-$$"
KIT_NAME="oneclick-e2e-kit-c-$$"
KIT_IMG="oneclick-e2e-kit"
WORK="/work"
HOST_TMP="$(mktemp -d)"
ENV_BASE_FILE="$HOST_TMP/env-base"
: > "$ENV_BASE_FILE"
KIT_CID=""
cleanup() {
  docker rm -f "$DIND_NAME" "$KIT_NAME" >/dev/null 2>&1 || true
  docker volume rm oneclick-e2e-work >/dev/null 2>&1 || true
  rm -rf "$HOST_TMP"
}
trap cleanup EXIT

# ---------------------------------------------------------------- kit 构建（离线）
build_kit_and_stubs() {
  local ctx="$HOST_TMP/ctx"
  mkdir -p "$ctx/common/deploy" "$ctx/solutions"
  cp "$REPO_ROOT"/common/deploy/{installer-lib.sh,installer-entry.sh,install.sh,gw-render.sh,svc,svc-lib.sh,selftest-lib.sh,gen-services.py} "$ctx/common/deploy/"
  cp -r "$REPO_ROOT"/common/deploy/templates "$ctx/common/deploy/" # v26 T-D3：公共报告模板随 kit
  cp -r "$REPO_ROOT/solutions/devbox-ssh" "$REPO_ROOT/solutions/devbox-gw" \
    "$REPO_ROOT/solutions/mcp-gw" "$ctx/solutions/"
  rm -f "$ctx"/solutions/*/deploy/values.yaml 2>/dev/null || true   # values.yaml 不入库口径
  cat > "$ctx/Dockerfile" <<'DKEOF'
FROM docker:27-cli
RUN (sed -i 's/dl-cdn.alpinelinux.org/mirrors.aliyun.com/g' /etc/apk/repositories 2>/dev/null; \
     apk add --no-cache bash python3 py3-yaml openssl) \
 || (sed -i 's/mirrors.aliyun.com/dl-cdn.alpinelinux.org/g' /etc/apk/repositories; \
     apk add --no-cache bash python3 py3-yaml openssl)
COPY common/ /kit/common/
COPY solutions/ /kit/solutions/
DKEOF
  echo "[kit] 构建离线 kit 镜像 $KIT_IMG ..."
  if ! docker build -q -t "$KIT_IMG" "$ctx" >/dev/null 2>&1; then
    echo "SKIP: kit 基础镜像 docker:27-cli 构建不可得（离线环境）"; exit 0
  fi
  echo "[stub] 构建 stub 业务镜像（busybox 代桩 + verify 薄壳）..."
  cat > "$ctx/stub-ssh.Dockerfile" <<'SDKEOF'
FROM busybox:latest
RUN mkdir -p /usr/local/share/devbox/tools/v21 /usr/local/bin \
 && printf '#!/bin/sh\nexit 0\n' > /usr/local/share/devbox/tools/v21/verify \
 && chmod +x /usr/local/share/devbox/tools/v21/verify \
 && printf '#!/bin/sh\nexec sleep 100000\n' > /usr/local/bin/entrypoint \
 && chmod +x /usr/local/bin/entrypoint \
 && printf '#!/bin/sh\nexec sleep 100000\n' > /entry.sh && chmod +x /entry.sh
CMD ["/entry.sh"]
SDKEOF
  docker build -q -t devbox-ssh-e2e -f "$ctx/stub-ssh.Dockerfile" "$ctx" >/dev/null 2>&1 \
    || { echo "SKIP: busybox 基础镜像不可得"; exit 0; }
  printf 'FROM busybox:latest\nCMD ["sleep","100000"]\n' \
    | docker build -q -t devbox-gw-e2e -f - "$ctx" >/dev/null 2>&1 || true
  printf 'FROM busybox:latest\nCMD ["sleep","100000"]\n' \
    | docker build -q -t mcp-gw-e2e -f - "$ctx" >/dev/null 2>&1 || true
}

# ---------------------------------------------------------------- dind 启动
start_dind() {
  echo "[dind] 启动 privileged dind ..."
  docker volume create oneclick-e2e-work >/dev/null
  docker rm -f "$DIND_NAME" >/dev/null 2>&1 || true
  if ! docker run -d --privileged --name "$DIND_NAME" \
      -v oneclick-e2e-work:"$WORK" "$DIND_IMAGE" >/dev/null; then
    echo "SKIP: 无法以 --privileged 启动 dind（嵌套环境受限）"; exit 0
  fi
  local i
  for i in $(seq 1 30); do
    docker exec "$DIND_NAME" docker info >/dev/null 2>&1 && break
    sleep 1
  done
  docker exec "$DIND_NAME" docker info >/dev/null 2>&1 \
    || { echo "SKIP: dind daemon 未就绪"; exit 0; }

  echo "[dind] 注入镜像（save|load，全离线）..."
  local img
  for img in "$KIT_IMG" devbox-ssh-e2e devbox-gw-e2e mcp-gw-e2e busybox:latest; do
    docker image inspect "$img" >/dev/null 2>&1 || { echo "SKIP: 镜像 $img 不可得"; exit 0; }
    docker save "$img" | docker exec -i "$DIND_NAME" docker load >/dev/null
  done

  echo "[dind] 部署 kit 目录与 kit 容器 ..."
  local cid tmpd="$HOST_TMP/kit-tree"
  cid="$(docker create "$KIT_IMG")"
  mkdir -p "$tmpd"
  docker cp "$cid:/kit" "$tmpd" >/dev/null
  docker rm "$cid" >/dev/null
  docker exec "$DIND_NAME" mkdir -p /kit
  docker cp "$tmpd/kit/." "$DIND_NAME":/kit >/dev/null
  KIT_CID="$(docker exec "$DIND_NAME" docker run -d --name "$KIT_NAME" \
    -v "$WORK:$WORK" -v /var/run/docker.sock:/var/run/docker.sock \
    --entrypoint sleep "$KIT_IMG" infinity)"
  [ -n "$KIT_CID" ] || { echo "SKIP: kit 容器启动失败"; exit 0; }
  echo "[dind] 就绪（kit 容器 $KIT_CID）"
}

# ---------------------------------------------------------------- 驱动原语
KD() { docker exec "$DIND_NAME" docker "$@"; }                    # dind daemon 视角
K()  { docker exec "$DIND_NAME" docker exec "$KIT_CID" "$@"; }    # kit 容器（无 stdin 注入）
KI() { # kit 容器 + stdin 喂换行（非交互读兜底）
  printf '\n%.0s' $(seq 1 24) | docker exec -i "$DIND_NAME" docker exec -i "$KIT_CID" "$@"
}

run_env_set() { printf '%s=%s\n' "$1" "$2" >>"$ENV_BASE_FILE"; }
run_env_reset() { : > "$ENV_BASE_FILE"; }

run_install() { # <sid> [installer_main 参数...] —— kit 容器内跑 install.sh（env 驱动 + --non-interactive）
  local sid="$1"; shift
  local env_args=() line
  while IFS= read -r line; do
    [ -n "$line" ] && env_args+=(-e "$line")
  done < "$ENV_BASE_FILE"
  docker exec "$DIND_NAME" docker exec "${env_args[@]}" "$KIT_CID" \
    bash /kit/common/deploy/install.sh --scheme "$sid" --non-interactive "$@" </dev/null
}

run_probe() { # 渲染探针：gw-render（离线，无 caddy，GW_VALIDATE=0 跳 validate）
  # 注：-e 标志须落在内层 docker exec（docker exec <c> <cmd> 之后不接受 exec 标志）
  K mkdir -p "$(dirname "$2")" 2>/dev/null || true
  docker exec "$DIND_NAME" docker exec \
    -e LAN_IP=127.0.0.1 -e ENABLE_TAILSCALE=0 -e WEB_PORT=8000 -e GW_VALIDATE=0 \
    -e ENABLE_FILES=1 -e ENABLE_MAGPIE=1 -e ENABLE_DSH=1 -e ENABLE_MCPGW=1 \
    "$KIT_CID" bash /kit/common/deploy/gw-render.sh --proxies "$1" --out "$2"
}

# assert_render <名称> <proxies路径> <产物路径> <expect|absent>
assert_render() {
  local label="$1" proxies="$2" out="$3" expect="$4" rc=1 plog=""
  plog="$(run_probe "$proxies" "$out" 2>&1)" && rc=0 || true
  chk "$label：gw-render 渲染探针 rc=0" "$([ "$rc" = "0" ] && echo 1 || echo 0)"
  [ "$rc" = "0" ] || note "渲染探针输出：$(printf '%s' "$plog" | tail -2 | tr '\n' '；')"
  local hit=0
  K grep -q "handle_path /proxies/mcp-gw/" "$out" 2>/dev/null && hit=1 || true
  if [ "$expect" = "expect" ]; then
    chk "$label：Caddyfile 含 mcp-gw 条目" "$hit"
  else
    chk "$label：Caddyfile 中 mcp-gw 条目消失" "$([ "$hit" = "0" ] && echo 1 || echo 0)"
  fi
}

assert_snapshot_structure() { # <snap-root>（kit 容器内路径）
  local snaproot="$1" ts d f
  ts="$(K sh -c "ls -1 '$snaproot' 2>/dev/null | sort | tail -n1" | tr -d '[:space:]')"
  chk "快照目录存在（installer-snapshots/<ts>）" "$([ -n "$ts" ] && echo 1 || echo 0)"
  [ -n "$ts" ] || return 0
  d="$snaproot/$ts"
  for f in digest env.hash env.bak compose.yml; do
    chk "快照 $ts/$f 存在且非空" "$(K sh -c "[ -s '$d/$f' ] && echo 1 || echo 0")"
  done
  chk "快照 env.hash 为 64 位 hex" \
    "$(K sh -c "cat '$d/env.hash'" | grep -qE '^[0-9a-f]{64}$' && echo 1 || echo 0)"
}

assert_env_matches_snapshot() { # <snap-root> <env路径> <基线sha> <label>
  local snaproot="$1" envf="$2" base_sha="$3" label="$4" ts d
  ts="$(K sh -c "ls -1 '$snaproot' 2>/dev/null | sort | tail -n1" | tr -d '[:space:]')"
  [ -n "$ts" ] || { bad "$label：无快照可比对"; return 0; }
  d="$snaproot/$ts"
  if K diff -q "$d/env.bak" "$envf" >/dev/null 2>&1; then
    ok "$label：.env 与快照 env.bak 一致"
  else
    bad "$label：.env 与快照 env.bak 不一致"
  fi
  chk "$label：.env 内容与升级前一致（sha256）" \
    "$([ "$(env_sha "$envf")" = "$base_sha" ] && echo 1 || echo 0)"
}

env_sha() {
  local v
  v="$(K sha256sum "$1" 2>/dev/null | awk '{print $1}' | tr -d '[:space:]')" || true
  printf '%s\n' "$v"
}

cid_of() {
  local v
  v="$(KD compose -p "$1" -f "$2" --env-file "$3" ps -q 2>/dev/null | head -n1 | tr -d '[:space:]')" || true
  printf '%s\n' "$v"
}
running_of() { KD compose -p "$1" -f "$2" --env-file "$3" ps --status running -q 2>/dev/null | grep -q .; }
volume_of() { # 栈命名卷名（compose 项目 label 过滤；命名卷由 compose 自动打 com.docker.compose.project=<proj>）
  local v
  v="$(KD volume ls -q --filter "label=com.docker.compose.project=$1" 2>/dev/null \
    | head -n1 | tr -d '[:space:]')" || true
  printf '%s\n' "$v"
}
vol_created() {
  local v
  v="$(KD volume inspect "$1" --format '{{.CreatedAt}}' 2>/dev/null | tr -d '[:space:]')" || true
  printf '%s\n' "$v"
}

assert_recreated_and_vol() { # <label> <proj> <compose> <env> <pre_cid> <pre_vol> <pre_vc>
  local label="$1" proj="$2" cf="$3" envf="$4" pre_cid="$5" pre_vol="$6" pre_vc="$7"
  local post_cid post_vol post_vc
  post_cid="$(cid_of "$proj" "$cf" "$envf")"
  chk "$label：容器重组（容器 ID 变化）" \
    "$([ -n "$post_cid" ] && [ "$post_cid" != "$pre_cid" ] && echo 1 || echo 0)"
  chk "$label：栈 running" "$(running_of "$proj" "$cf" "$envf" && echo 1 || echo 0)"
  if [ -n "$pre_vol" ]; then
    post_vol="$(volume_of "$proj" "$cf" "$envf")"
    post_vc="$(vol_created "$post_vol")"
    chk "$label：数据卷名不变（$pre_vol）" "$([ -n "$post_vol" ] && [ "$post_vol" = "$pre_vol" ] && echo 1 || echo 0)"
    chk "$label：数据卷创建时间戳不变（$pre_vc）" "$([ -n "$post_vc" ] && [ "$post_vc" = "$pre_vc" ] && echo 1 || echo 0)"
  fi
}

# ---------------------------------------------------------------- 场景：devbox-gw upgrade + rollback
run_devbox_gw_upgrade() {
  echo "=== 场景 devbox-gw-upgrade / rollback ==="
  run_env_reset
  run_env_set DEPLOY_DIR "$WORK/gw"
  run_env_set DEPLOY_IMAGE devbox-gw-e2e
  run_env_set DEPLOY_MODE standalone
  run_env_set DEPLOY_WEB_PORT 8000
  run_env_set DEPLOY_ENABLE_TAILSCALE 0
  run_env_set DEPLOY_TS_AUTHKEY e2e-sk-secret-value-0123456789
  run_env_set DEPLOY_UPSTREAM_CONTAINER devbox

  echo "[1/4] fresh 安装"
  local log_f="$HOST_TMP/gw-fresh.log"
  if run_install devbox-gw >"$log_f" 2>&1; then
    ok "fresh：install.sh rc=0"
  else
    bad "fresh：install.sh rc=0"; note "日志尾部：$(tail -5 "$log_f" | tr '\n' ' ')"; return 0
  fi
  chk "fresh：compose.yml 生成" "$(K sh -c "[ -s '$WORK/gw/compose.yml' ] && echo 1 || echo 0")"
  chk "fresh：.env 生成" "$(K sh -c "[ -s '$WORK/gw/.env' ] && echo 1 || echo 0")"
  chk "fresh：proxies.yaml 落位" "$(K sh -c "[ -s '$WORK/gw/proxies.yaml' ] && echo 1 || echo 0")"
  chk "fresh：proxies.yaml 可被 pyyaml 解析" \
    "$(K python3 -c "import yaml,sys; yaml.safe_load(open(sys.argv[1])); print(1)" "$WORK/gw/proxies.yaml" >/dev/null 2>&1 && echo 1 || echo 0)"
  assert_render "fresh" "$WORK/gw/proxies.yaml" "$WORK/caddy-probe/Caddyfile.fresh" expect
  chk "fresh：standalone 网络已建（devbox-gw-gw-net）" \
    "$(KD network ls --format '{{.Name}}' 2>/dev/null | grep -q 'gw-net' && echo 1 || echo 0)"
  chk "fresh：.env 含 ENABLE_TS_SERVE=0（TS=0 derive）" \
    "$(K grep -q '^DEPLOY_ENABLE_TS_SERVE=0$' "$WORK/gw/.env" && echo 1 || echo 0)"
  chk "fresh：栈 running" "$(running_of devbox-gw "$WORK/gw/compose.yml" "$WORK/gw/.env" && echo 1 || echo 0)"

  local pre_cid pre_vol pre_vc pre_env_sha
  pre_cid="$(cid_of devbox-gw "$WORK/gw/compose.yml" "$WORK/gw/.env")"
  pre_vol="$(volume_of devbox-gw "$WORK/gw/compose.yml" "$WORK/gw/.env")"
  pre_vc="$(vol_created "$pre_vol")"
  pre_env_sha="$(env_sha "$WORK/gw/.env")"
  note "基线：容器=${pre_cid:0:12} 卷=${pre_vol:-<无>} 卷创建=${pre_vc:-<无>}"

  echo "[2/4] 修改部署目录 proxies.yaml（注释 mcp-gw 条目）→ 编辑生效验证"
  # 双层 exec 均须 -i 使 heredoc 进容器 python stdin（KI 会以换行冲掉脚本）
  docker exec -i "$DIND_NAME" docker exec -i "$KIT_CID" \
    python3 - "$WORK/gw/proxies.yaml" <<'PYEOF' >/dev/null 2>&1 || true
import re, sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = re.sub(r"(?m)^(\s*- name: mcp-gw)$", r"# \1", s)
open(p, "w", encoding="utf-8").write(s)
PYEOF
  assert_render "编辑后" "$WORK/gw/proxies.yaml" "$WORK/caddy-probe/Caddyfile.edited" absent

  echo "[3/4] install.sh --upgrade（env 驱动 = 幂等菜单 [U] 升级路径）"
  local log_u="$HOST_TMP/gw-upgrade.log"
  if run_install devbox-gw --upgrade >"$log_u" 2>&1; then
    ok "upgrade：install.sh --upgrade rc=0"
  else
    bad "upgrade：install.sh --upgrade rc=0"; note "日志尾部：$(tail -5 "$log_u" | tr '\n' ' ')"
  fi
  chk "upgrade：日志含「升级模式：沿用既有 .env」（幂等 [U] 路径生效）" \
    "$(grep -q "升级模式" "$log_u" && echo 1 || echo 0)"
  chk "upgrade：未重新问卷（无「问卷开始」）" \
    "$(grep -q "问卷开始" "$log_u" && echo 0 || echo 1)"
  assert_recreated_and_vol "upgrade" devbox-gw "$WORK/gw/compose.yml" "$WORK/gw/.env" \
    "$pre_cid" "$pre_vol" "$pre_vc"
  chk "upgrade：compose 重组证据（standalone 网络存在）" \
    "$(KD network ls --format '{{.Name}}' 2>/dev/null | grep -q 'gw-net' && echo 1 || echo 0)"
  chk "upgrade：.env 内容不变（沿用既有 .env）" \
    "$([ "$(env_sha "$WORK/gw/.env")" = "$pre_env_sha" ] && echo 1 || echo 0)"
  assert_snapshot_structure "$WORK/gw/installer-snapshots"
  local snap_ts snap_d
  snap_ts="$(K sh -c "ls -1 '$WORK/gw/installer-snapshots' 2>/dev/null | sort | tail -n1" | tr -d '[:space:]')"
  snap_d="$WORK/gw/installer-snapshots/$snap_ts"
  chk "upgrade：快照 env.hash == 升级前 .env sha256" \
    "$([ "$(K cat "$snap_d/env.hash" 2>/dev/null | tr -d '[:space:]')" = "$pre_env_sha" ] && echo 1 || echo 0)"
  warn "upgrade：proxies.yaml 恢复模板态含 mcp-gw（重渲染覆盖操作者编辑——安装器既定行为，观察项）" \
    "$(K grep -q "name: mcp-gw" "$WORK/gw/proxies.yaml" && echo 1 || echo 0)"

  echo "[4/4] install.sh --rollback（回上一快照）"
  local upg_cid log_r="$HOST_TMP/gw-rollback.log"
  upg_cid="$(cid_of devbox-gw "$WORK/gw/compose.yml" "$WORK/gw/.env")"
  if run_install devbox-gw --rollback >"$log_r" 2>&1; then
    ok "rollback：install.sh --rollback rc=0"
  else
    bad "rollback：install.sh --rollback rc=0"; note "日志尾部：$(tail -5 "$log_r" | tr '\n' ' ')"
  fi
  chk "rollback：日志含「回滚目标镜像」（digest 固定回滚语义）" \
    "$(grep -q "回滚目标镜像" "$log_r" && echo 1 || echo 0)"
  assert_env_matches_snapshot "$WORK/gw/installer-snapshots" "$WORK/gw/.env" "$pre_env_sha" "rollback"
  assert_render "rollback" "$WORK/gw/proxies.yaml" "$WORK/caddy-probe/Caddyfile.rollback" expect
  assert_recreated_and_vol "rollback" devbox-gw "$WORK/gw/compose.yml" "$WORK/gw/.env" \
    "$upg_cid" "$pre_vol" "$pre_vc"
}

# ---------------------------------------------------------------- 场景：devbox-ssh upgrade
run_devbox_ssh_upgrade() {
  echo "=== 场景 devbox-ssh-upgrade ==="
  run_env_reset
  run_env_set DEPLOY_DIR "$WORK"
  run_env_set DEPLOY_IMAGE devbox-ssh-e2e
  run_env_set DEPLOY_WEB_PORT 8020   # all 连跑隔离：gw standalone 场景已占 8000

  echo "[1/4] fresh 安装"
  local log_f="$HOST_TMP/ssh-fresh.log"
  if run_install devbox-ssh >"$log_f" 2>&1; then
    ok "fresh：install.sh rc=0"
  else
    bad "fresh：install.sh rc=0"; note "日志尾部：$(tail -5 "$log_f" | tr '\n' ' ')"; return 0
  fi
  chk "fresh：compose.yml 生成" "$(K sh -c "[ -s '$WORK/compose.yml' ] && echo 1 || echo 0")"
  chk "fresh：compose 含 8020:8020" "$(K grep -q "8020:8020" "$WORK/compose.yml" && echo 1 || echo 0)"
  chk "fresh：栈 running" "$(running_of devbox-ssh "$WORK/compose.yml" "$WORK/.env" && echo 1 || echo 0)"

  echo "—— 部署报告断言（v26 T-D3，拍板 d）——"
  local rep pw sec
  rep="$(K sh -c "ls -1 '$WORK/reports' 2>/dev/null | sort | tail -n1" | tr -d '[:space:]')"
  chk "fresh：reports/部署报告-<ts>.md 生成" "$([ -n "$rep" ] && echo 1 || echo 0)"
  if [ -n "$rep" ]; then
    rep="$WORK/reports/$rep"
    chk "报告：文件名时间戳格式" \
      "$(printf '%s' "$rep" | grep -qE '部署报告-[0-9]{8}-[0-9]{6}\.md$' && echo 1 || echo 0)"
    for sec in "基本信息" "镜像 digest" "问卷摘要" "各步执行结果" "容器状态表" "验证清单结果" "告警与遗留"; do
      chk "报告：必需节「$sec」" "$(K grep -qF "$sec" "$rep" && echo 1 || echo 0)"
    done
    chk "报告：各步 rc 行齐（问卷/渲染/拉栈/verify钩子）" \
      "$(K grep -qE '^\| 问卷 \| 0 \|' "$rep" && K grep -qE '^\| 渲染 \| 0 \|' "$rep" \
        && K grep -qE '^\| 拉栈 \| 0 \|' "$rep" && K grep -qE '^\| verify钩子 \| 0 \|' "$rep" && echo 1 || echo 0)"
    chk "报告：容器状态表含在役容器（devbox-ssh，running）" \
      "$(K grep -qE '\| devbox-ssh \|' "$rep" && K grep -qiE 'running' "$rep" && echo 1 || echo 0)"
    chk "报告：镜像 digest sha256 形态可见" \
      "$(K grep -qE 'sha256:[0-9a-f]{6,}' "$rep" && echo 1 || echo 0)"
    chk "报告：模板占位无残留" \
      "$(K grep -qE '\$\{[A-Za-z_][A-Za-z0-9_]*\}' "$rep" && echo 0 || echo 1)"
    pw="$(K sh -c "sed -n 's/^DEPLOY_ADMIN_PASSWORD=//p' '$WORK/.env'" | tr -d '[:space:]')"
    if [ -n "$pw" ]; then
      chk "报告：管理员密码未明文（脱敏生效）" \
        "$(K grep -F -q "$pw" "$rep" && echo 0 || echo 1)"
      chk "报告：[REDACTED] 标记存在" "$(K grep -qF '[REDACTED]' "$rep" && echo 1 || echo 0)"
    else
      note "报告：.env 无管理员密码值可校验（跳过脱敏断言）"
    fi
  fi

  local pre_cid pre_env_sha
  pre_cid="$(cid_of devbox-ssh "$WORK/compose.yml" "$WORK/.env")"

  echo "[2/4] 改 .env 端口 8000→8021"
  K sed -i "s/^DEPLOY_WEB_PORT=8020\$/DEPLOY_WEB_PORT=8021/" "$WORK/.env"
  chk "env 已改：DEPLOY_WEB_PORT=8021" \
    "$(K grep -q "^DEPLOY_WEB_PORT=8021\$" "$WORK/.env" && echo 1 || echo 0)"
  # 升级前基线取「编辑后、--upgrade 前」的 .env（快照 env.hash 对应此刻内容）
  pre_env_sha="$(env_sha "$WORK/.env")"

  echo "[3/4] install.sh --upgrade"
  local log_u="$HOST_TMP/ssh-upgrade.log"
  if run_install devbox-ssh --upgrade >"$log_u" 2>&1; then
    ok "upgrade：install.sh --upgrade rc=0"
  else
    bad "upgrade：install.sh --upgrade rc=0"; note "日志尾部：$(tail -5 "$log_u" | tr '\n' ' ')"
  fi
  chk "upgrade：compose 含 8021:8021（端口变化生效）" \
    "$(K grep -q "8021:8021" "$WORK/compose.yml" && echo 1 || echo 0)"
  chk "upgrade：compose 不再含 8020:8020" \
    "$(K grep -q "8020:8020" "$WORK/compose.yml" && echo 0 || echo 1)"
  chk "upgrade：.env 保留 DEPLOY_WEB_PORT=8021" \
    "$(K grep -q "^DEPLOY_WEB_PORT=8021\$" "$WORK/.env" && echo 1 || echo 0)"
  chk "upgrade：容器重组（ID 变化）" \
    "$([ "$(cid_of devbox-ssh "$WORK/compose.yml" "$WORK/.env")" != "$pre_cid" ] && echo 1 || echo 0)"
  chk "upgrade：栈 running" "$(running_of devbox-ssh "$WORK/compose.yml" "$WORK/.env" && echo 1 || echo 0)"
  chk "upgrade：日志含「升级模式」（幂等 [U] 路径生效）" \
    "$(grep -q "升级模式" "$log_u" && echo 1 || echo 0)"
  assert_snapshot_structure "$WORK/installer-snapshots"
  local snap_ts
  snap_ts="$(K sh -c "ls -1 '$WORK/installer-snapshots' 2>/dev/null | sort | tail -n1" | tr -d '[:space:]')"
  chk "upgrade：快照 env.hash == 升级前 .env sha256" \
    "$([ "$(K cat "$WORK/installer-snapshots/$snap_ts/env.hash" 2>/dev/null | tr -d '[:space:]')" = "$pre_env_sha" ] && echo 1 || echo 0)"

  echo "[4/5] svc 三动作断言（v24 SV-3：bin/svc + services.yaml + svc.d 插件）"
  chk "svc：bin/svc 落位（可执行）" "$(K sh -c "[ -x '$WORK/bin/svc' ] && echo 1 || echo 0")"
  chk "svc：services.yaml 派生存在" "$(K sh -c "[ -s '$WORK/services.yaml' ] && echo 1 || echo 0")"
  chk "svc：help rc=0（统一入口可用）" \
    "$(K sh -c "cd '$WORK' && bin/svc help >/dev/null 2>&1" && echo 1 || echo 0)"
  local ssh_help
  ssh_help="$(K sh -c "cd '$WORK' && bin/svc help 2>&1" || true)"
  chk "svc：help 服务全集含插件服务（files）" \
    "$(printf '%s' "$ssh_help" | grep -q "files" && echo 1 || echo 0)"
  chk "svc：files help 含插件正文（svc.d 插件覆盖生效）" \
    "$(K sh -c "cd '$WORK' && bin/svc files help 2>&1" | grep -q "插件正文（files）" && echo 1 || echo 0)"
  chk "svc：devbox-ssh status rc=0（容器健康，container_name 契约）" \
    "$(K sh -c "cd '$WORK' && bin/svc devbox-ssh status >/dev/null 2>&1" && echo 1 || echo 0)"
  local ssh_test_rc=0
  K sh -c "cd '$WORK' && bin/svc devbox-ssh test --level L1 >/dev/null 2>&1" || ssh_test_rc=$?
  chk "svc：devbox-ssh test --level L1 可执行（rc∈{0,1}；桩镜像无监听失败属预期）" \
    "$([ "$ssh_test_rc" = 0 ] || [ "$ssh_test_rc" = 1 ] && echo 1 || echo 0)"
  chk "svc：test 后 selftest/results.json 生成且 summary.total>0" \
    "$(K python3 -c "
import json
try:
    d = json.load(open('$WORK/selftest/results.json'))
    s = d.get('summary') or {}
    print(1 if s.get('total', 0) > 0 else 0)
except Exception:
    print(0)")"

  echo "[5/5] 场景结束"
}

# ---------------------------------------------------------------- 场景：mcp-gw 三步问卷（v24 SV-1~3）
run_mcpgw_survey() {
  echo "=== 场景 mcp-gw-survey（三步问卷 × svc × selftest）==="
  run_env_reset
  local MD="$WORK/mcp-gw"
  run_env_set DEPLOY_DIR "$MD"
  run_env_set DEPLOY_IMAGE mcp-gw-e2e
  # 三步问卷 env 注入（双类型 × 2 实例；PORT_* 不注入——断言引擎 9101 起跨类型自动递增）
  run_env_set DEPLOY_MCPGW_TYPES gerrit,github
  run_env_set DEPLOY_MCPGW_INST_GERRIT 2
  run_env_set DEPLOY_MCPGW_INST_GITHUB 2
  run_env_set DEPLOY_MCPGW_GERRIT_BASE_URL_1 https://gerrit-e2e-1.example
  run_env_set DEPLOY_MCPGW_GERRIT_BASE_URL_2 https://gerrit-e2e-2.example
  run_env_set DEPLOY_MCPGW_GERRIT_USERNAME_1 e2e-user-1
  run_env_set DEPLOY_MCPGW_GERRIT_USERNAME_2 e2e-user-2
  run_env_set DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_1 e2e-gerrit-pass-1
  run_env_set DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_2 e2e-gerrit-pass-2
  run_env_set DEPLOY_MCPGW_GITHUB_BASE_URL_1 https://github-e2e-1.example
  run_env_set DEPLOY_MCPGW_GITHUB_BASE_URL_2 https://github-e2e-2.example
  run_env_set DEPLOY_MCPGW_GITHUB_PAT_1 ghp_e2e_token_1
  run_env_set DEPLOY_MCPGW_GITHUB_PAT_2 ghp_e2e_token_2

  echo "[1/4] fresh 安装（三步问卷 env 驱动）"
  local log_f="$HOST_TMP/mcp-fresh.log"
  if run_install mcp-gw >"$log_f" 2>&1; then
    ok "fresh：install.sh rc=0"
  else
    bad "fresh：install.sh rc=0"; note "日志尾部：$(tail -5 "$log_f" | tr '\n' ' ')"; return 0
  fi
  chk "fresh：config.yaml 生成且 0600" \
    "$(K sh -c "[ -s '$MD/config.yaml' ] && [ \"\$(stat -c %a '$MD/config.yaml' 2>/dev/null)\" = 600 ] && echo 1 || echo 0")"
  chk "fresh：bin/svc 落位（可执行）" "$(K sh -c "[ -x '$MD/bin/svc' ] && echo 1 || echo 0")"

  echo "[2/4] config.yaml services 段结构（双类型×2 实例 / 9101 递增 / 凭证落位）"
  chk "config：类型×实例展开 + 端口递增 + 凭证 + 用例内嵌" "$(K python3 -c "
import yaml
try:
    d = yaml.safe_load(open('$MD/config.yaml'))
    c = d.get('config') or {}
    ss = c.get('services') or {}
    g = (ss.get('gerrit') or {}).get('instances') or []
    h = (ss.get('github') or {}).get('instances') or []
    ports = [i.get('endpoint', {}).get('port') for i in g + h]
    ok = (d.get('meta', {}).get('schema_version') == '3.0'
          and c.get('listen') == 8888
          and [i.get('id') for i in g] == ['main', 'gerrit-2']
          and [i.get('id') for i in h] == ['main', 'github-2']
          and ports == [9101, 9102, 9103, 9104]
          and g[0].get('http_password') == 'e2e-gerrit-pass-1'
          and g[1].get('http_password') == 'e2e-gerrit-pass-2'
          and h[0].get('pat') == 'ghp_e2e_token_1'
          and h[1].get('pat') == 'ghp_e2e_token_2'
          and all(i.get('endpoint', {}).get('transport') == 'streamable-http' for i in g + h)
          and all(i.get('tests') and i['tests'][0].get('expect_status') == 200 for i in g + h))
    print(1 if ok else 0)
except Exception:
    print(0)")"

  echo "[3/4] services.yaml 派生 + 首轮自检 results.json 契约"
  chk "派生：services.yaml 存在（mcpgw 条目 + meta.generator）" "$(K python3 -c "
import yaml
try:
    d = yaml.safe_load(open('$MD/services.yaml'))
    s = (d.get('services') or {}).get('mcpgw') or {}
    gen = (d.get('meta') or {}).get('generator', '')
    ok = ('gen-services' in gen
          and s.get('container') == 'mcp-gw'
          and s.get('compose') == 'mcp-gw'
          and int(s.get('port') or 0) == 8888
          and s.get('level') == 'L1'
          and (s.get('tests') or [{}])[0].get('id') == 'healthz')
    print(1 if ok else 0)
except Exception:
    print(0)")"
  chk "fresh：首轮自检 results.json（cases 九键 + summary 四键 + total>0）" "$(K python3 -c "
import json
try:
    d = json.load(open('$MD/selftest/results.json'))
    keys = {'id', 'service', 'instance', 'type', 'target', 'expect', 'actual', 'pass', 'duration_ms'}
    ok = ('level' in d and 'cases' in d and 'summary' in d
          and all(keys <= set(c) for c in d['cases'])
          and all(k in (d.get('summary') or {}) for k in ('total', 'pass', 'fail', 'skip'))
          and (d.get('summary') or {}).get('total', 0) > 0)
    print(1 if ok else 0)
except Exception:
    print(0)")"

  echo "[4/4] svc help mcpgw 实例清单 + svc mcpgw test --level L1"
  local mcphelp
  mcphelp="$(K sh -c "cd '$MD' && bin/svc help mcpgw 2>&1" || true)"
  chk "svc help mcpgw：实例路由表（:9101 起，四实例可见）" \
    "$(printf '%s' "$mcphelp" | grep -q ':9101' && printf '%s' "$mcphelp" | grep -q 'gerrit-2' && printf '%s' "$mcphelp" | grep -q 'github-2' && echo 1 || echo 0)"
  chk "svc help mcpgw：路由 /mcp/github-2 可见" \
    "$(printf '%s' "$mcphelp" | grep -q '/mcp/github-2' && echo 1 || echo 0)"
  chk "svc help mcpgw：mcpgw 插件正文拼接（svc.d 覆盖生效）" \
    "$(printf '%s' "$mcphelp" | grep -q '插件正文（mcpgw）' && echo 1 || echo 0)"
  local t_rc=0
  K sh -c "cd '$MD' && bin/svc mcpgw test --level L1 >/dev/null 2>&1" || t_rc=$?
  chk "svc mcpgw test --level L1 可执行（rc∈{0,1}；busybox 桩探针失败属预期）" \
    "$([ "$t_rc" = 0 ] || [ "$t_rc" = 1 ] && echo 1 || echo 0)"
  chk "svc test：results.json level=L1 且 summary.total>0" "$(K python3 -c "
import json
try:
    d = json.load(open('$MD/selftest/results.json'))
    print(1 if d.get('level') == 'L1' and (d.get('summary') or {}).get('total', 0) > 0 else 0)
except Exception:
    print(0)")"
  echo "[5/5] 场景结束"
}

# ---------------------------------------------------------------- main
SID="${1:-devbox-gw}"
echo "=== oneclick-e2e（GW-5：dind 全离线，场景=$SID）==="
build_kit_and_stubs
start_dind

case "$SID" in
  devbox-gw)  run_devbox_gw_upgrade ;;
  devbox-ssh) run_devbox_ssh_upgrade ;;
  mcp-gw)     run_mcpgw_survey ;;
  all)        run_devbox_gw_upgrade; run_devbox_ssh_upgrade; run_mcpgw_survey ;;
  *) echo "SKIP: 未知场景 $SID（支持 devbox-ssh / devbox-gw / mcp-gw / all）"; exit 0 ;;
esac

echo
echo "=== 汇总：PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -gt 0 ] && exit 1
exit 0
