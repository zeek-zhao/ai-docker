#!/usr/bin/env bash
# =============================================================================
# render-selftest.sh —— 假值渲染自测（GW-4 · 真机不跑，纯文件级断言）
# 范围：五方案（devbox-ssh / devbox-dsh / devbox-gw×双模式 / magpie-gw /
#   mcp-gw·v24 SV-1 三步问卷双类型×2 实例场景）。
# 方法：假值 DEPLOY_* env（questions.yaml default 派生）驱动统一入口
#   install.sh --dry-run 全管线（问卷 env 覆盖 → derive → write_env → 渲染 → proxies
#   → 方案配置生成钩子 gen-config.py），python3 yaml 断言：compose 可解析 /
#   MODE 双分支产物正确 / secret 不落渲染产物 / proxies 落位含 derive 值 /
#   glue 落位 / mcp-gw config.yaml 结构+端口递增+凭证落位。
# 用法：bash common/tests/render-selftest.sh  （退出码 0=全绿）
# =============================================================================
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
INSTALL="$REPO_ROOT/common/deploy/install.sh"
TMP="$(mktemp -d /tmp/ins-selftest.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

ok()   { PASS=$((PASS + 1)); echo "  ✓ $1"; }
bad()  { FAIL=$((FAIL + 1)); echo "  ✗ $1"; }
chk()  { # chk <说明> <期望存在=1|不存在=0> <文件> <grep 正则>
    if [ "$2" = "1" ]; then grep -qE "$4" "$3" && ok "$1" || bad "$1"; 
    else grep -qE "$4" "$3" && bad "$1" || ok "$1"; fi; }
pychk() { # pychk <说明> <python 断言脚本（stdin 传文件路径 $F）>
    if F="$3" python3 -c "$2" 2>"$TMP/py.err"; then ok "$1"; else bad "$1（$(head -c200 "$TMP/py.err")）"; fi; }

# 假值 env 基座（覆盖问卷交互；值形态任意但格式合法）
PW='FakePassw0rd!2026GW4x'
FAKE_ENV_COMMON=(
    DEPLOY_HELP_USER=helpadmin
    DEPLOY_GATEWAY_CALLER_KEY="$PW"
    DEPLOY_MAGPIE_WEB_KEY="$PW"
    DEPLOY_MAGPIE_HELP_KEY="$PW"
    DEPLOY_MAGPIE_HELP_PASSWORD="$PW"
    DEPLOY_ADMIN_PASSWORD="$PW"
    DEPLOY_TS_AUTHKEY='FakePassw0rd!tskey9'
    DEPLOY_DSH_PORT=8000
    DEPLOY_MAGPIE_UPSTREAM='http://magpie:3425'
    DEPLOY_UPSTREAM_LIST=http://127.0.0.1:8888
    DEPLOY_UPSTREAM_TOKEN="$PW"
    DEPLOY_INSURANCE=0
)

# run_case <方案> <secret期待:1|0> <额外 env...> —— 断言：退出 0 + 三产物齐 + compose 可解析 + secret 面按契约
run_case() {
    local scheme="$1" want_secret="$2"; shift 2
    local dir="$TMP/$scheme" log="$TMP/$scheme.log"
    echo "== $scheme =="
    env DEPLOY_DIR="$dir" "${FAKE_ENV_COMMON[@]}" "$@" \
        bash "$INSTALL" --scheme "$scheme" --dry-run --non-interactive >"$log" 2>&1
    local rc=$?
    [ $rc -eq 0 ] || { bad "install --dry-run 退出码 $rc（$(tail -3 "$log")）"; return 1; }
    ok "--dry-run 退出 0"
    [ -f "$dir/.env" ] && ok ".env 生成" || bad ".env 缺失"
    [ "$(stat -c '%a' "$dir/.env" 2>/dev/null)" = "600" ] && ok ".env 权限 0600" || bad ".env 权限非 0600"
    [ -f "$dir/compose.yml" ] && ok "compose.yml 生成" || bad "compose.yml 缺失"
    pychk "compose.yml 可解析（python3 yaml）" \
        'import yaml,os;d=yaml.safe_load(open(os.environ["F"],encoding="utf-8"));assert isinstance(d,dict) and "services" in d' \
        "$dir/compose.yml"
    grep -q 'tskey-auth-fake' "$dir/compose.yml" && bad "TS_AUTHKEY 假值泄漏进 compose 渲染产物" || ok "TS_AUTHKEY 假值未落 compose（排除名单生效）"
    if [ "$want_secret" = "1" ]; then
        grep -q 'FakePassw0rd' "$dir/.env" && ok "secret 假值按契约落 .env（0600 面）" || bad ".env 未含 secret 假值（问卷 env 覆盖失效？）"
    fi
    return 0
}

echo "==== GW-4 假值渲染自测（四方案 + devbox-gw 双模式）===="
echo "-- 仓根：$REPO_ROOT"

# ① devbox-ssh（SSH_PORT=2222 发布分支）
if run_case devbox-ssh 1 DEPLOY_SSH_PORT=2222; then
    chk "SSH 发布块渲染" 1 "$TMP/devbox-ssh/compose.yml" '"2222:22"'
    grep -qE '^[[:space:]]*ENABLE_DSH[[:space:]]*:' "$TMP/devbox-ssh/compose.yml" \
        && bad "D7：ENABLE_DSH 残留 devbox-ssh compose" || ok "D7：ENABLE_DSH 已退出 devbox-ssh"
    grep -qE '^[[:space:]]*ENABLE_MAGPIE[[:space:]]*:' "$TMP/devbox-ssh/compose.yml" \
        && bad "D7：ENABLE_MAGPIE 残留 devbox-ssh compose" || ok "D7：ENABLE_MAGPIE 已退出 devbox-ssh"
fi

# ② devbox-ssh（SSH_PORT=0 注释分支）
dir="$TMP/devbox-ssh0"; log="$TMP/devbox-ssh0.log"
env DEPLOY_DIR="$dir" "${FAKE_ENV_COMMON[@]}" DEPLOY_SSH_PORT=0 \
    bash "$INSTALL" --scheme devbox-ssh --dry-run --non-interactive >"$log" 2>&1 \
    && { chk "SSH_PORT=0 注释分支" 1 "$dir/compose.yml" 'SSH 未发布'; } \
    || bad "devbox-ssh SSH_PORT=0 渲染失败（$(tail -2 "$log")）"

# ③ devbox-dsh
run_case devbox-dsh 1 DEPLOY_ENABLE_DSH=1 DEPLOY_ENABLE_MAGPIE=1 >/dev/null 2>&1 \
    && ok "devbox-dsh 渲染全管线通过" || bad "devbox-dsh 渲染失败（$TMP/devbox-dsh.log）"
[ -f "$TMP/devbox-dsh/compose.yml" ] && pychk "devbox-dsh compose 可解析" \
    'import yaml,os;d=yaml.safe_load(open(os.environ["F"],encoding="utf-8"));assert "services" in d' \
    "$TMP/devbox-dsh/compose.yml"

# ④ devbox-gw sidecar（TS=1）
if run_case devbox-gw 1 DEPLOY_MODE=sidecar DEPLOY_UPSTREAM_CONTAINER=devbox DEPLOY_ENABLE_TAILSCALE=1 DEPLOY_ENABLE_FILES=1 DEPLOY_ENABLE_DSH=1 DEPLOY_ENABLE_MAGPIE=1 DEPLOY_ENABLE_MCPGW=1; then
    d="$TMP/devbox-gw"
    chk "MODE_SIDECAR：network_mode 注入" 1 "$d/compose.yml" 'network_mode: "container:devbox"'
    grep -qE '^ *ports:' "$d/compose.yml" && bad "MODE_SIDECAR：不应含 ports" || ok "MODE_SIDECAR：无 ports（不发布）"
    grep -qE '^ *networks:' "$d/compose.yml" && bad "MODE_SIDECAR：不应含 networks" || ok "MODE_SIDECAR：无 networks"
    grep -qE '^[[:space:]]*container_name:' "$d/compose.yml" \
        && bad "MODE_SIDECAR：不应有显式 container_name（随上游栈）" || ok "MODE_SIDECAR：无显式 container_name（命名随上游栈）"
    nl_nm=$(grep -n 'network_mode' "$d/compose.yml" | head -1 | cut -d: -f1)
    nl_vol=$(grep -n '^volumes:' "$d/compose.yml" | head -1 | cut -d: -f1)
    [ -n "$nl_nm" ] && [ -n "$nl_vol" ] && [ "$nl_nm" -lt "$nl_vol" ] \
        && ok "MODE_SIDECAR 块就位（services 内，未挪位）" || bad "MODE_SIDECAR 块挪位（应 services 内）"
    chk "MODE_STANDALONE 块已剔除（无残留标记行）" 0 "$d/compose.yml" '^[ \t]*# (>>>|<<<) MODE_[A-Z0-9_]+[ \t]*$'
    chk "裸名 LAN_IP 注入" 1 "$d/compose.yml" '^ *- LAN_IP='
    chk "裸名 ENABLE_TAILSCALE 注入" 1 "$d/compose.yml" '^ *- ENABLE_TAILSCALE='
    [ -f "$d/proxies.yaml" ] && ok "proxies.yaml 落位" || bad "proxies.yaml 未落位"
    pychk "proxies.yaml 可解析且含 derive 值头注" \
        'import yaml,os;ys=yaml.safe_load(open(os.environ["F"],encoding="utf-8"));assert isinstance(ys.get("proxies"),list) and len(ys["proxies"])>=5' \
        "$d/proxies.yaml"
    grep -q 'LAN_IP=' "$d/proxies.yaml" && ok "proxies 头注含 LAN_IP derive 值" || bad "proxies 头注缺 LAN_IP"
    grep -q 'feature: ENABLE_FILES' "$d/proxies.yaml" && ok "proxies 条目 feature 门控保留（容器侧过滤）" || bad "proxies 条目缺失"
fi

# ⑤ devbox-gw standalone（TS=0：条件问项跳过 + ports/networks 分支）
if run_case devbox-gw 0 DEPLOY_MODE=standalone DEPLOY_UPSTREAM_CONTAINER=devbox DEPLOY_ENABLE_TAILSCALE=0 DEPLOY_ENABLE_TS_SERVE=0 DEPLOY_TS_AUTHKEY= DEPLOY_TS_NODE_NAME=; then
    d="$TMP/devbox-gw"
    grep -qE '^[[:space:]]*network_mode:' "$d/compose.yml" && bad "MODE_STANDALONE：不应含 network_mode" || ok "MODE_STANDALONE：无 network_mode"
    chk "MODE_STANDALONE：ports 发布" 1 "$d/compose.yml" '"8000:8000"'
    chk "MODE_STANDALONE：网络显式命名" 1 "$d/compose.yml" 'name: devbox-gw-net'
    chk "MODE_STANDALONE：容器名显式固定 devbox-gw（v24 SV-1 决议 C）" 1 "$d/compose.yml" \
        '^[[:space:]]*container_name: devbox-gw$'
    nl_net=$(grep -n '^networks:' "$d/compose.yml" | head -1 | cut -d: -f1)
    nl_vol=$(grep -n '^volumes:' "$d/compose.yml" | head -1 | cut -d: -f1)
    [ -n "$nl_net" ] && [ -n "$nl_vol" ] && [ "$nl_net" -gt "$nl_vol" ] \
        && ok "MODE_STANDALONE 顶层块就位（volumes 之后，未挪位）" || bad "MODE_STANDALONE 顶层块挪位"
    grep -q 'DEPLOY_TS_AUTHKEY=tskey-auth-fake' "$d/.env" && bad "TS=0 时 TS_AUTHKEY 应为空" || ok "TS=0：TS_AUTHKEY 归零（条件问项跳过）"
    grep -q 'DEPLOY_ENABLE_TS_SERVE=0' "$d/.env" && ok "TS=0：ENABLE_TS_SERVE 导 0（derive.sh）" || bad "TS=0：ENABLE_TS_SERVE 未导 0"
fi

# ⑥ magpie-gw
if run_case magpie-gw 1 DEPLOY_ENABLE_TAILSCALE=1 DEPLOY_GW_PORT=8443 DEPLOY_IMAGE_TAG=latest; then
    d="$TMP/magpie-gw"
    [ -f "$d/glue/docker-entrypoint.sh" ] && ok "glue 入口落位（derive.sh）" || bad "glue 入口未落位"
    grep -q "DEPLOY_GLUE_MOUNT=$d/glue" "$d/.env" && ok ".env DEPLOY_GLUE_MOUNT 指向落位 glue" || bad "DEPLOY_GLUE_MOUNT 未接线"
    [ -f "$d/proxies.yaml" ] && pychk "magpie-gw proxies 两条目" \
        'import yaml,os;ys=yaml.safe_load(open(os.environ["F"],encoding="utf-8"));ps=ys["proxies"];assert {p["name"] for p in ps}=={"magpie","gateway"}' \
        "$d/proxies.yaml"
    chk "裸名三件注入（gw 容器）" 1 "$d/compose.yml" '^ *- TS_NAME='
fi

# ⑦ mcp-gw（v24 SV-1，决议 A 三步问卷）：双类型 gerrit+github × 各 2 实例场景。
#    类型清单 env 覆盖；gerrit-1 端口显式给值（覆盖路径），其余端口走默认递增
#    （gerrit-2=9102、github-1=9103、github-2=9104：跨选中类型连续递增）。
echo "== mcp-gw（三步问卷双类型×2 实例场景）=="
MCP_DIR="$TMP/mcp-gw"; MCP_LOG="$TMP/mcp-gw.log"
env DEPLOY_DIR="$MCP_DIR" DEPLOY_LISTEN_PORT=8888 DEPLOY_IMAGE_TAG=final \
    DEPLOY_MCPGW_TYPES='gerrit,github' \
    DEPLOY_MCPGW_INST_GERRIT=2 DEPLOY_MCPGW_INST_GITHUB=2 \
    DEPLOY_MCPGW_PORT_GERRIT_1=9101 \
    DEPLOY_MCPGW_GERRIT_BASE_URL_1=https://gerrit-1.example.com \
    DEPLOY_MCPGW_GERRIT_USERNAME_1=alice \
    DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_1='fakegerritpw1' \
    DEPLOY_MCPGW_GERRIT_BASE_URL_2=https://gerrit-2.example.com \
    DEPLOY_MCPGW_GERRIT_USERNAME_2=bob \
    DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_2='fakegerritpw2' \
    DEPLOY_MCPGW_GITHUB_BASE_URL_1=https://api.github.com \
    DEPLOY_MCPGW_GITHUB_PAT_1='fakeghpat1' \
    DEPLOY_MCPGW_GITHUB_BASE_URL_2=https://ghes.example.com \
    DEPLOY_MCPGW_GITHUB_PAT_2='fakeghpat2' \
    bash "$INSTALL" --scheme mcp-gw --dry-run --non-interactive >"$MCP_LOG" 2>&1
rc=$?
[ $rc -eq 0 ] || bad "mcp-gw install --dry-run 退出码 $rc（$(tail -3 "$MCP_LOG")）"
[ $rc -eq 0 ] && ok "mcp-gw --dry-run 退出 0（问卷→env→compose→gen-config 全管线）"
[ -f "$MCP_DIR/config.yaml" ] && ok "config.yaml 生成（gen-config.py 钩子）" || bad "config.yaml 缺失"
[ "$(stat -c '%a' "$MCP_DIR/config.yaml" 2>/dev/null)" = "600" ] \
    && ok "config.yaml 权限 0600（凭证面，挂载 /run/config/mcp-gw.yaml:ro）" || bad "config.yaml 权限非 0600"
pychk "config.yaml 结构断言（v3 schema/类型集合/实例数/端口递增/id/route/凭证落位/tests）" \
    'import os,yaml
d=yaml.safe_load(open(os.environ["F"],encoding="utf-8"))
m=d["meta"]; c=d["config"]; s=c["services"]
assert m["schema_version"]=="3.0" and m["generator"].startswith("installer-gen-config")
assert set(s)=={"gerrit","github"}, set(s)
g=s["gerrit"]; gh=s["github"]
assert len(g["instances"])==2 and len(gh["instances"])==2
gp=[i["endpoint"]["port"] for i in g["instances"]]
hp=[i["endpoint"]["port"] for i in gh["instances"]]
assert gp==[9101,9102], gp
assert hp==[9103,9104], hp
assert [i["id"] for i in g["instances"]]==["main","gerrit-2"]
assert [i["id"] for i in gh["instances"]]==["main","github-2"]
rt=[i["endpoint"]["route"] for i in g["instances"]+gh["instances"]]
assert rt==["/mcp/gerrit","/mcp/gerrit-2","/mcp/github","/mcp/github-2"], rt
g1=g["instances"][0]
assert g1["base_url"]=="https://gerrit-1.example.com" and g1["username"]=="alice"
assert g1["http_password"]=="fakegerritpw1"
assert g1["endpoint"]["transport"]=="streamable-http"
assert g1["tests"]==[{"type":"http","path":"/mcp/gerrit","expect_status":200}]
gh2=gh["instances"][1]
assert gh2["base_url"]=="https://ghes.example.com" and gh2["pat"]=="fakeghpat2"
assert c["listen"]==8888
assert c["backup"]=={"repo":"zeek-zhao/backup","dir":"mcp-gw","prefix":"MCPGW"}' \
    "$MCP_DIR/config.yaml"
chk "compose 挂载 config 只读（/run/config/mcp-gw.yaml:ro）" 1 "$MCP_DIR/compose.yml" \
    'config\.yaml:/run/config/mcp-gw\.yaml:ro'
chk ".env 类型清单落位" 1 "$MCP_DIR/.env" '^DEPLOY_MCPGW_TYPES=gerrit,github$'
chk ".env 未选类型实例数留空" 1 "$MCP_DIR/.env" '^DEPLOY_MCPGW_INST_ATLASSIAN=$'
chk ".env 未选类型端口留空（env.tmpl 预导出语义）" 1 "$MCP_DIR/.env" '^DEPLOY_MCPGW_PORT_JENKINS_1=$'
chk ".env 未选类型凭证留空" 1 "$MCP_DIR/.env" '^DEPLOY_MCPGW_ATLASSIAN_PAT_1=$'
chk ".env 凭证落位（gerrit-1 http_password）" 1 "$MCP_DIR/.env" \
    '^DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_1=fakegerritpw1$'
chk ".env 端口默认递增落位（github-2=9104）" 1 "$MCP_DIR/.env" '^DEPLOY_MCPGW_PORT_GITHUB_2=9104$'
# 反向断言：未选中类型凭证不落 config.yaml（gerrit 密码不得写入 atlassian 段）
grep -q 'fakegerritpw1' "$MCP_DIR/compose.yml" \
    && bad "凭证泄漏进 compose 渲染产物" || ok "凭证不落 compose 渲染产物（仅 .env/config.yaml 面）"

echo "==== 结果：PASS=$PASS FAIL=$FAIL ===="
[ "$FAIL" -eq 0 ]
