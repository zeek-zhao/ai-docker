#!/usr/bin/env bash
# =============================================================================
# svc-selftest.sh —— svc 框架自测（v24 SV-3 · 真机不跑 docker，纯桩件断言）
# 范围：svc 入口用法/服务全集、插件覆盖默认（桩插件）、插件专属守护、
#   undeploy 需 --yes、compose 包装 cd 语义、svc help 正文（yaml 条目+插件差异）、
#   svc test --service 过滤透传、gen-services.py 派生（五方案真实输入）。
# 方法：fixture 部署目录（bin/{svc,lib.sh,selftest-lib 桩,svc.d/桩插件} + services.yaml）
#   + PATH 前置 docker 桩（记录 CWD 与参数）；退出码 0=全绿。
# 用法：bash common/tests/svc-selftest.sh
# =============================================================================
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
COMMON="$REPO_ROOT/common/deploy"
TMP="$(mktemp -d /tmp/svc-selftest.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "  ✓ $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  ✗ $1"; }
has() { # has <说明> <haystack文件> <needle>
    grep -qF -- "$3" "$2" && ok "$1" || bad "$1"
}
lacks() { # lacks <说明> <文件> <needle>：文件缺失视为不含
    if [ ! -f "$2" ] || ! grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1"; fi
}

echo "==== ① bash -n 语法（svc 框架 + 五方案插件）===="
SYN_BAD=0
for f in "$COMMON/svc" "$COMMON/svc-lib.sh" "$COMMON/installer-lib.sh" \
         "$COMMON"/selftest-lib.sh "$REPO_ROOT"/solutions/*/deploy/svc.d/*.sh; do
    bash -n "$f" 2>&1 | grep -q . && { bad "bash -n $f"; SYN_BAD=1; }
done
[ "$SYN_BAD" = "0" ] && ok "bash -n 全过（svc/svc-lib/installer-lib/selftest-lib + 7 插件）"

echo "==== ② gen-services.py 派生（五方案真实输入）===="
G="$TMP/gen"; mkdir -p "$G"
printf 'DEPLOY_WEB_PORT=8443\nDEPLOY_SSH_PORT=2222\nDEPLOY_DSH_PORT=8000\nDEPLOY_LISTEN_PORT=8888\nDEPLOY_MODE=sidecar\nDEPLOY_UPSTREAM_CONTAINER=devbox-ssh\nPULL_POLICY=missing\nDEPLOY_IMAGE=x:1\n' > "$G/.env"
GEN_OK=1
for s in devbox-ssh devbox-dsh devbox-gw magpie-gw; do
    python3 "$COMMON/gen-services.py" "$REPO_ROOT/solutions/$s/deploy/templates/compose.yml.tmpl" \
        "$REPO_ROOT/solutions/$s/deploy/questions.yaml" --solution "$s" \
        --env-file "$G/.env" --out "$G/$s.yaml" >/dev/null 2>&1 || { bad "gen $s 退出码非0"; GEN_OK=0; }
done
python3 "$COMMON/gen-services.py" "$REPO_ROOT/solutions/mcp-gw/deploy/templates/compose.yml.tmpl" \
    "$REPO_ROOT/solutions/mcp-gw/deploy/questions.yaml" --solution mcp-gw \
    --env-file "$G/.env" --config "$REPO_ROOT/solutions/mcp-gw/config/mcp-gw.example.yaml" \
    --out "$G/mcp-gw.yaml" >/dev/null 2>&1 || { bad "gen mcp-gw 退出码非0"; GEN_OK=0; }
[ "$GEN_OK" = "1" ] && ok "五方案 services.yaml 派生退出 0"
python3 "$COMMON/gen-services.py" --check "$G/mcp-gw.yaml" >/dev/null 2>&1 && ok "--check 往返校验通过" || bad "--check 往返校验失败"
python3 - "$G" <<'PY' && ok "名称映射/实例展开断言（gateway←gw、dsh←devbox、mcpgw×4 实例）" || bad "名称映射/实例展开断言失败"
import sys, yaml
g = sys.argv[1]
gw = yaml.safe_load(open(g + "/devbox-gw.yaml"))["services"]
assert gw["gateway"]["compose"] == "gw" and gw["gateway"]["container"] == "gw", gw
dsh = yaml.safe_load(open(g + "/devbox-dsh.yaml"))["services"]
assert dsh["dsh"]["compose"] == "devbox" and dsh["dsh"]["container"] == "devbox", dsh
mp = yaml.safe_load(open(g + "/magpie-gw.yaml"))["services"]
assert mp["magpie"]["compose"] == "magpie" and "hub" in mp, mp
mc = yaml.safe_load(open(g + "/mcp-gw.yaml"))["services"]["mcpgw"]
assert mc["compose"] == "mcp-gw" and len(mc["instances"]) == 4, mc
assert all(i.get("tests") for i in mc["instances"]), mc
PY

echo "==== ③ fixture 部署目录（桩 docker / 桩 selftest-lib / 桩插件）===="
F="$TMP/deploy"; mkdir -p "$F/bin/svc.d"
cp "$COMMON/svc" "$F/bin/svc"; cp "$COMMON/svc-lib.sh" "$F/bin/lib.sh"; chmod 755 "$F/bin/svc" "$F/bin/lib.sh"
cat > "$F/services.yaml" <<'EOF'
meta: {project: projx}
services:
  web:
    container: web-ctr
    compose: web
    port: 8080
    level: L1
    help: web 前端服务（fixture）
    tests: [{type: http, port: 8080, path: /healthz, expect_status: 200, level: L1}]
  db:
    container: db-ctr
    compose: db
    port: null
    level: L1
    help: db 存储（fixture）
    tests: []
EOF
# 桩 selftest-lib：只回显参数，验证 --service/--project/--level 透传
cat > "$F/bin/selftest-lib.sh" <<'EOF'
st_run_all() { echo "ST_RUN_ALL $*"; return 0; }
EOF
# 桩插件：web 覆盖 status+help；orphan 为插件专属服务（仅 help）
cat > "$F/bin/svc.d/web.sh" <<'EOF'
svc_help_text() { echo "PLUGIN_HELP_TEXT_WEB"; }
svc_status() { echo "PLUGIN_STATUS_OVERRIDE"; return 0; }
EOF
cat > "$F/bin/svc.d/orphan.sh" <<'EOF'
svc_help_text() { echo "PLUGIN_HELP_TEXT_ORPHAN"; }
EOF
chmod 755 "$F/bin/svc.d/"*.sh
# 桩 docker：记录 CWD+参数（compose ps -q 返回假容器 ID；inspect 回 running）
mkdir -p "$TMP/fakebin"
cat > "$TMP/fakebin/docker" <<'EOF'
#!/usr/bin/env bash
echo "CWD=$(pwd) ARGS=$*" >> "$(dirname "${BASH_SOURCE[0]}")/../docker.log"
if [ "$1" = "compose" ] && [ "$2" = "ps" ] && [ "$3" = "-q" ]; then echo "fake-ctr-id"; exit 0; fi
if [ "$1" = "inspect" ]; then echo "running"; exit 0; fi
exit 0
EOF
chmod 755 "$TMP/fakebin/docker"
svc() { # 在 fixture 环境跑 svc（PATH 桩优先；隔离 PWD 证明 cd 语义）
    (cd /tmp && PATH="$TMP/fakebin:$PATH" SVC_DEPLOY_DIR="$F" "$F/bin/svc" "$@")
}

echo "==== ④ svc 入口用法 ===="
svc >/dev/null 2>&1; [ $? -eq 2 ] && ok "无参 → usage 退出码 2" || bad "无参退出码非 2"
svc web frobnicate >/dev/null 2>&1; [ $? -eq 2 ] && ok "未知动作 → 退出码 2" || bad "未知动作退出码非 2"
svc nosuch status >/dev/null 2>&1; [ $? -eq 2 ] && ok "未知服务 → 退出码 2" || bad "未知服务退出码非 2"
svc help > "$TMP/help.out" 2>&1 && ok "svc help 退出 0" || bad "svc help 退出码非 0"
has "help 含动作清单" "$TMP/help.out" "deploy | undeploy | status | test | upgrade | rollback | logs | help"
has "help 服务全集含插件 orphan" "$TMP/help.out" "orphan"

echo "==== ⑤ svc help 差异正文（yaml 条目 + 插件正文）===="
svc help web > "$TMP/hw.out" 2>&1
has "web help 含 yaml 条目说明" "$TMP/hw.out" "web 前端服务（fixture）"
has "web help 含容器/端口/分级渲染" "$TMP/hw.out" "web-ctr"
has "web help 含插件正文" "$TMP/hw.out" "PLUGIN_HELP_TEXT_WEB"
svc help orphan > "$TMP/ho.out" 2>&1
has "orphan（插件专属）help 含插件正文" "$TMP/ho.out" "PLUGIN_HELP_TEXT_ORPHAN"
svc help mcpgw >/dev/null 2>&1; [ $? -eq 2 ] && ok "fixture 外服务（mcpgw）→ 退出码 2" || bad "未知服务 mcpgw 未拒绝"

echo "==== ⑥ 插件覆盖默认 / 插件专属守护 ===="
svc web status > "$TMP/sw.out" 2>&1; [ $? -eq 0 ] || bad "svc status web 退出码非 0"
has "插件覆盖默认（status）" "$TMP/sw.out" "PLUGIN_STATUS_OVERRIDE"
lacks "默认 status 实现未被走（无容器健康行）" "$TMP/sw.out" "容器健康"
svc orphan status > "$TMP/so.out" 2>&1; [ $? -ne 0 ] && ok "orphan status 无插件实现 → 默认守护拒绝 rc≠0" || bad "orphan status 应失败"
has "orphan 提示插件专属" "$TMP/so.out" "插件专属服务"
svc orphan deploy > "$TMP/do.out" 2>&1; [ $? -ne 0 ] && ok "orphan deploy 守护拒绝 rc≠0" || bad "orphan deploy 应失败"

echo "==== ⑦ svc test --service 过滤透传 ===="
svc web test > "$TMP/tw.out" 2>&1; [ $? -eq 0 ] || bad "svc test web 退出码非 0"
has "selftest 收到 --service web" "$TMP/tw.out" "--service web"
has "selftest 收到 --project projx（meta.project）" "$TMP/tw.out" "--project projx"
svc web test --level L1 > "$TMP/tw2.out" 2>&1
has "--level 透传 selftest" "$TMP/tw2.out" "--level L1"

echo "==== ⑧ undeploy 危险动作需 --yes ===="
rm -f "$TMP/docker.log"
svc web undeploy </dev/null > "$TMP/u1.out" 2>&1; [ $? -ne 0 ] && ok "非交互无 --yes → 拒绝 rc≠0" || bad "undeploy 无 --yes 应失败"
lacks "拒绝后未执行 compose rm" "$TMP/docker.log" "rm -sf"
svc web undeploy --yes </dev/null > "$TMP/u2.out" 2>&1; [ $? -eq 0 ] && ok "--yes 放行 rc=0" || bad "undeploy --yes 应成功"
has "compose rm -sf web 已执行" "$TMP/docker.log" "rm -sf web"

echo "==== ⑨ compose 包装 cd 语义 / logs 默认参数 ===="
rm -f "$TMP/docker.log"
svc db logs --no-follow >/dev/null 2>&1
grep -qF "CWD=$F " "$TMP/docker.log" && ok "compose 包装自动 cd 部署目录（CWD=$F）" || bad "compose 包装未 cd 部署目录（$(head -1 "$TMP/docker.log" 2>/dev/null)）"
grep -qE "ARGS=compose -p projx logs --tail 100 db" "$TMP/docker.log" && ok "logs 默认 --tail 100 且不带 -f（--no-follow）" || bad "logs 参数不符（$(grep logs "$TMP/docker.log")）"
rm -f "$TMP/docker.log"
svc db status >/dev/null 2>&1
grep -qE "ARGS=compose -p projx ps db" "$TMP/docker.log" && ok "默认 status 走 compose ps <compose名>" || bad "默认 status compose ps 缺失"

echo ""
echo "==================== svc-selftest 结果：PASS=$PASS FAIL=$FAIL ====================" 
[ "$FAIL" = "0" ] || exit 1
exit 0
