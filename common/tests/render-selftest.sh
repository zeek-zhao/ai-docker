#!/usr/bin/env bash
# =============================================================================
# render-selftest.sh —— 假值渲染自测（GW-4 · 真机不跑，纯文件级断言）
# 范围：五方案（devbox-ssh / devbox-dsh / devbox-gw×双模式+默认模式 / magpie-gw /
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
trap 'rm -rf "$TMP"; [ -n "${ST_PID:-}" ] && kill "$ST_PID" 2>/dev/null; true' EXIT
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
    INS_FORCE_PORT=1   # v27.1：自检宿主常驻现役栈（8000/8443/8888 必然占用）——渲染自检非端口探测，显式豁免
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
    env DEPLOY_DIR="$dir" DEPLOY_PROJECT="ins-self-$scheme" "${FAKE_ENV_COMMON[@]}" "$@" \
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
env DEPLOY_DIR="$dir" DEPLOY_PROJECT="ins-self-devbox-ssh" "${FAKE_ENV_COMMON[@]}" DEPLOY_SSH_PORT=0 \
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

# ⑤ devbox-gw standalone（TS=0：条件问项跳过 + ports/networks 分支；v28-P0″：
#    不再注 DEPLOY_UPSTREAM_CONTAINER 幻影值——NET_NAME 由 derive.sh 派生 devbox-gw-net）
if run_case devbox-gw 0 DEPLOY_MODE=standalone DEPLOY_ENABLE_TAILSCALE=0 DEPLOY_ENABLE_TS_SERVE=0 DEPLOY_TS_AUTHKEY= DEPLOY_TS_NODE_NAME=; then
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

# ⑤b devbox-gw 默认模式（v28-P0″：不答 DEPLOY_MODE → 问卷默认 standalone，
#    上游容器名问项被 ins_ask_skip 跳过、.env 落空值——幻影默认值回归哨兵）
if run_case devbox-gw 0 DEPLOY_ENABLE_TAILSCALE=0 DEPLOY_ENABLE_TS_SERVE=0 DEPLOY_TS_AUTHKEY= DEPLOY_TS_NODE_NAME=; then
    d="$TMP/devbox-gw"
    grep -qE '^[[:space:]]*network_mode:' "$d/compose.yml" && bad "默认模式：不应含 network_mode（幻影 container:devbox 回归！）" || ok "默认模式：无 network_mode（standalone 默认生效）"
    chk "默认模式：ports 发布" 1 "$d/compose.yml" '"8000:8000"'
    chk "默认模式：容器名显式固定 devbox-gw" 1 "$d/compose.yml" '^[[:space:]]*container_name: devbox-gw$'
    grep -q '^DEPLOY_MODE=standalone' "$d/.env" && ok "默认模式：.env DEPLOY_MODE=standalone（问卷默认）" || bad "默认模式：.env DEPLOY_MODE 非 standalone"
    grep -q '^DEPLOY_UPSTREAM_CONTAINER=$' "$d/.env" && ok "默认模式：DEPLOY_UPSTREAM_CONTAINER 空（幻影默认已取消）" || bad "默认模式：DEPLOY_UPSTREAM_CONTAINER 非空"
    chk "默认模式：GW-4 网络名回退 devbox-gw-net（空上游不渲染非法空名）" 1 "$d/compose.yml" 'name: devbox-gw-net'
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
env DEPLOY_DIR="$MCP_DIR" DEPLOY_PROJECT="ins-self-mcp-gw" INS_FORCE_PORT=1 DEPLOY_LISTEN_PORT=8888 DEPLOY_IMAGE_TAG=final \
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
chk ".env 未选类型凭证留空（v28 拆分：jira_pat）" 1 "$MCP_DIR/.env" '^DEPLOY_MCPGW_ATLASSIAN_JIRA_PAT_1=$'
chk ".env 未选类型凭证留空（v28 拆分：confluence_pat）" 1 "$MCP_DIR/.env" '^DEPLOY_MCPGW_ATLASSIAN_CONFLUENCE_PAT_1=$'
chk ".env 凭证落位（gerrit-1 http_password）" 1 "$MCP_DIR/.env" \
    '^DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_1=fakegerritpw1$'
chk ".env 端口默认递增落位（github-2=9104）" 1 "$MCP_DIR/.env" '^DEPLOY_MCPGW_PORT_GITHUB_2=9104$'
# 反向断言：未选中类型凭证不落 config.yaml（gerrit 密码不得写入 atlassian 段）
grep -q 'fakegerritpw1' "$MCP_DIR/compose.yml" \
    && bad "凭证泄漏进 compose 渲染产物" || ok "凭证不落 compose 渲染产物（仅 .env/config.yaml 面）"

# =============================================================================
# v26 T-D3：部署报告 ins_write_report——纯文件级单元渲染（假值 env + 假 rc/告警注入，
#   拍板 d）。断言：文件名时间戳格式 / 模板占位全替换 / 必需节齐全 / 凭证脱敏
#   （命名 KEY/PASSWORD/TOKEN/AUTHKEY/SECRET 规则 + secret 标志兜底）/
#   各步 rc 行 / 告警行 / 镜像 digest compose 口径回落 / dry-run 不产报告 / 模板解析序。
# =============================================================================
echo "==== v26 T-D3 部署报告（ins_write_report 单元渲染）===="
# shellcheck disable=SC1091
source "$REPO_ROOT/common/deploy/installer-lib.sh"

RP="$TMP/report-unit"; mkdir -p "$RP"
printf '# 假部署目录（报告单元渲染）\nimage: ghcr.io/example/fake-report-image:v26\n' > "$RP/compose.yml"
export DEPLOY_DIR="$RP" DEPLOY_WEB_PORT=8443 DEPLOY_SSH_PORT=2222 DEPLOY_IMAGE_TAG=latest \
    DEPLOY_ENABLE_VPN=0 DEPLOY_ENABLE_TLS=1 DEPLOY_ENABLE_TAILSCALE=1 \
    DEPLOY_ADMIN_PASSWORD="$PW" \
    DEPLOY_TS_AUTHKEY="$PW" \
    DEPLOY_REPORT_FAKE_TOKEN="$PW" \
    DEPLOY_REPORT_FAKE_PAT_1="$PW"
INS_SOLUTION_ID="devbox-ssh"
INS_PROJECT="ins-report-selftest-fake" # 假项目名：无在役容器 → 镜像 digest 走 compose 口径
INS_ACTION="fresh"
INS_VERIFY_RC=0
INS_MULTI_ROWS='DEPLOY_TS_AUTHKEY|TS 接入密钥||any|0||0
DEPLOY_REPORT_FAKE_TOKEN|报告假 TOKEN||any|0||0
DEPLOY_REPORT_FAKE_PAT_1|report 实例1 PAT||nonempty|1||1'
INS_STEP_RCROWS="问卷|0|DEPLOY_* env 覆盖/交互作答
derive|0|DEPLOY_IMAGE/PULL_POLICY 等派生
渲染|0|env/compose/proxies/config/services/svc 落位
拉栈|0|全部容器 running
verify钩子|0|verify 通过
首轮自检|0|无 selftest 产物（方案未带自检或派生缺失）"
INS_WARN_LOG='[ins][警告] 部署报告自测假告警样例'
INS_QUIET=1
ins_write_report "$RP" "$REPO_ROOT/solutions/devbox-ssh/deploy" \
    "$REPO_ROOT/solutions/devbox-ssh/deploy/questions.yaml"
REP="$(ls -1 "$RP/reports"/部署报告-*.md 2>/dev/null | head -n1)"
[ -n "$REP" ] && ok "报告文件生成（reports/部署报告-*.md）" || bad "报告文件未生成"
printf '%s' "$REP" | grep -qE '/部署报告-[0-9]{8}-[0-9]{6}\.md$' \
    && ok "报告文件名时间戳格式（YYYYMMDD-HHMMSS.md）" || bad "报告文件名时间戳格式不符：$REP"
[ "$(ls -1 "$RP/reports" 2>/dev/null | wc -l | tr -d ' ')" = "1" ] \
    && ok "单轮安装恰生成 1 份报告" || bad "报告份数异常"
grep -qE '^# 部署报告 —— devbox-ssh$' "$REP" && ok "报告标题含方案 ID" || bad "报告标题缺方案 ID"
grep -qE '部署时间 \| [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} [+-][0-9]{4}' "$REP" \
    && ok "部署时间行格式（含时区偏移）" || bad "部署时间行格式不符"
for sec in "基本信息" "镜像 digest" "问卷摘要" "各步执行结果" "容器状态表" "验证清单结果" "告警与遗留"; do
    grep -qF "$sec" "$REP" && ok "必需节齐全：$sec" || bad "缺必需节：$sec"
done
grep -qE '\$\{[A-Za-z_][A-Za-z0-9_]*\}' "$REP" \
    && bad "模板占位残留（未全替换）" || ok "模板占位全替换（无 \${VAR} 残留）"
grep -qF 'ghcr.io/example/fake-report-image:v26' "$REP" \
    && ok "镜像 digest compose 口径回落（容器不在役）" || bad "镜像 digest 缺 compose 口径行"
grep -qF '[REDACTED]' "$REP" && ok "凭证脱敏标记存在" || bad "无 [REDACTED] 脱敏标记"
grep -qF "$PW" "$REP" && bad "凭证假值明文泄漏进报告（管理员密码/AUTHKEY/TOKEN/PAT 之一）" \
    || ok "四类凭证假值均未明文（管理员密码+AUTHKEY+TOKEN 命名规则 + PAT secret 兜底）"
grep -qF 'DEPLOY_REPORT_FAKE_PAT_1' "$REP" && ok "multi-instance 动态变量入摘要" \
    || bad "multi-instance 动态变量未入问卷摘要"
grep -qE '`DEPLOY_WEB_PORT` \| 8443' "$REP" \
    && ok "非凭证值明文可见（DEPLOY_WEB_PORT=8443，未过度脱敏）" || bad "非凭证值不可见（脱敏过度？）"
grep -qE '^\| 问卷 \| 0 \| DEPLOY_\* env 覆盖/交互作答 \|' "$REP" && ok "各步 rc：问卷行" || bad "各步 rc 缺问卷行"
grep -qE '^\| derive \| 0 \| ' "$REP" && ok "各步 rc：derive 行" || bad "各步 rc 缺 derive 行"
grep -qE '^\| 渲染 \| 0 \| ' "$REP" && ok "各步 rc：渲染行" || bad "各步 rc 缺渲染行"
grep -qE '^\| 拉栈 \| 0 \| 全部容器 running \|' "$REP" && ok "各步 rc：拉栈行" || bad "各步 rc 缺拉栈行"
grep -qE '^\| verify钩子 \| 0 \| verify 通过 \|' "$REP" && ok "各步 rc：verify钩子行" || bad "各步 rc 缺 verify钩子行"
grep -qF '部署报告自测假告警样例' "$REP" && ok "告警行收集（ins_warn → 报告）" || bad "告警行未收集"
grep -qE 'verify 钩子：通过（rc=0）' "$REP" && ok "验证清单：verify 通过行" || bad "验证清单缺 verify 通过行"
grep -qE '首轮自检：无 selftest/results\.json' "$REP" && ok "验证清单：自检空态回落" || bad "验证清单缺自检空态"
grep -qE '（无容器在役|docker 不可用）' "$REP" && ok "容器状态表空态回落（假项目无容器）" || bad "容器状态表空态缺失"
grep -qE '^\| - \| 遗留' "$REP" && bad "无遗留却报遗留" || ok "无 rc≠0 步骤时不误报遗留"
# ins_report_redact 单元直测（拍板 d 脱敏规则边界）
[ "$(ins_report_redact DEPLOY_TS_AUTHKEY x)" = "[REDACTED]" ] \
    && ok "redact：AUTHKEY 命名规则" || bad "redact：AUTHKEY 规则失效"
[ "$(ins_report_redact deploy_fake_secret_v y)" = "[REDACTED]" ] \
    && ok "redact：SECRET 小写不敏感" || bad "redact：大小写敏感"
[ "$(ins_report_redact DEPLOY_FAKE_PAT v 1)" = "[REDACTED]" ] \
    && ok "redact：secret 标志兜底" || bad "redact：标志兜底失效"
[ "$(ins_report_redact DEPLOY_WEB_PORT 8443)" = "8443" ] \
    && ok "redact：非凭证原样" || bad "redact：非凭证误脱敏"
[ "$(ins_report_redact DEPLOY_EMPTY_VAR '')" = "（空）" ] \
    && ok "redact：空值占位" || bad "redact：空值占位异常"
# 模板解析序：方案级覆盖 > 公共；dry-run 路径不产报告
mkdir -p "$TMP/ovr/templates/reports"
printf '## 方案级覆盖模板 ${INS_REPORT_SOLUTION}\n' > "$TMP/ovr/templates/reports/deploy-report.md.tmpl"
T="$(ins_report_resolve_tmpl "$TMP/ovr")"
[ "$T" = "$TMP/ovr/templates/reports/deploy-report.md.tmpl" ] \
    && ok "模板解析序：方案级优先" || bad "模板解析序：方案级未优先（$T）"
T="$(ins_report_resolve_tmpl "$TMP/nonexist-sdir")"
[ "$T" = "$REPO_ROOT/common/deploy/templates/reports/deploy-report.md.tmpl" ] \
    && ok "模板解析序：公共模板回落" || bad "模板解析序：公共回落失败（$T）"
[ ! -d "$TMP/devbox-ssh/reports" ] && ok "dry-run 不生成报告（仅成功收尾产出）" \
    || bad "dry-run 生成报告（超出契约）"

# =============================================================================
# v24 SV-2：自检引擎 st_run_all（fixture 部署目录 + 本地 http.server 真探针）
# 断言：L1 fail 阻断 L2 / L1 过跑 L2（含 L2 PASS）/ results.json schema 完整性 /
#   表格输出含 FAIL 行 / --no-color 无 ANSI / services.yaml 优先于 tests.yaml /
#   mcp-gw config.yaml 派生（gateway-healthz + 实例展开）
# =============================================================================
echo "==== v24 SV-2 自检引擎（st_run_all 双级语义）===="
# shellcheck disable=SC1091
source "$REPO_ROOT/common/deploy/selftest-lib.sh"

ST_PORT=$((20000 + RANDOM % 20000))
ST_DOC="$TMP/st-docroot"; mkdir -p "$ST_DOC"
printf 'ok\n' >"$ST_DOC/index.html"; printf 'ok\n' >"$ST_DOC/healthz"
python3 -m http.server "$ST_PORT" --bind 127.0.0.1 --directory "$ST_DOC" >/dev/null 2>&1 &
ST_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
    (exec 3<>"/dev/tcp/127.0.0.1/$ST_PORT") 2>/dev/null && { exec 3>&- 3<&- 2>/dev/null; break; }
    sleep 0.3
done

stj() { # stj <说明> <python 断言（env: F=results.json PORT=ST_PORT）>
    if F="$2" PORT="$ST_PORT" python3 -c "$3" 2>"$TMP/stj.err"; then ok "$1"; else bad "$1（$(head -c1000 "$TMP/stj.err")）"; fi
}

# --- 用例 A：L1 有 fail → 阻断 L2（整级 skip），rc=1 ---
A="$TMP/st-a"; mkdir -p "$A"
cat >"$A/tests.yaml" <<EOF
tests:
  - {id: web-ok,   type: http, port: $ST_PORT, path: /, expect_status: 200}
  - {id: tcp-dead, type: tcp,  port: 1}
  - {id: mcp-stub, type: mcp,  port: $ST_PORT}
EOF
A_OUT="$(ST_GW_HOST=127.0.0.1 ST_GW_PORT=$ST_PORT st_run_all "$A" --level all 2>/dev/null)"; A_RC=$?
[ "$A_RC" -eq 1 ] && ok "用例A：L1 fail → 退出码 1" || bad "用例A：退出码=$A_RC（期望 1）"
stj "用例A：results.json schema 完整（顶层键 + case 九键 + summary 一致性）" "$A/selftest/results.json" '
import json,os,sys
d=json.load(open(os.environ["F"],encoding="utf-8"))
assert set(d)=={"timestamp","host","level","cases","summary"}, set(d)
assert d["level"]=="all"
s=d["summary"]; c=d["cases"]
assert set(s)=={"total","pass","fail","skip"}, set(s)
assert s["total"]==len(c), (s,len(c))
def is_skip(x):
    a=str(x.get("actual",""));return a.startswith("skip") or a.startswith("stub")
n_pass=sum(1 for x in c if x["pass"] is True); n_skip=sum(1 for x in c if is_skip(x))
assert s["pass"]==n_pass and s["skip"]==n_skip and s["fail"]==s["total"]-n_pass-n_skip
assert all(isinstance(x["pass"],bool) for x in c)
for x in c:
    assert set(x)=={"id","service","instance","type","target","expect","actual","pass","duration_ms"}, set(x)
    assert isinstance(x["duration_ms"],int) and x["duration_ms"]>=0
    assert x["id"].endswith("@L1") or x["id"].endswith("@L2")
'
stj "用例A：行数与分级语义（L1 3 行；L1 fail → L2 整级 skip）" "$A/selftest/results.json" '
import json,os
d=json.load(open(os.environ["F"],encoding="utf-8"))
c=d["cases"]
l1=[x for x in c if x["id"].endswith("@L1")]; l2=[x for x in c if x["id"].endswith("@L2")]
assert len(l1)==3 and len(l2)==2, ([x["id"] for x in c],)
assert next(x for x in l1 if x["id"]=="web-ok@L1")["pass"] is True
assert next(x for x in l1 if x["id"]=="tcp-dead@L1")["pass"] is False
stub=next(x for x in l1 if x["id"]=="mcp-stub@L1")
assert stub["pass"] is False and stub["actual"].startswith("stub")
assert all(x["pass"] is False and x["actual"].startswith("skip") for x in l2), l2
assert d["summary"]=={"total":5,"pass":1,"fail":1,"skip":3}, d["summary"]
'
echo "$A_OUT" | grep -q "FAIL" && ok "用例A：终端表格输出含 FAIL 行" || bad "用例A：表格无 FAIL 行"
ST_NOCOLOR_OUT="$(st_run_all "$A" --level all --no-color 2>/dev/null)"
case "$ST_NOCOLOR_OUT" in *$'\033'*) bad "用例A：--no-color 仍输出 ANSI" ;; *) ok "用例A：--no-color 无 ANSI 转义" ;; esac

# --- 用例 B：L1 全绿 → 跑 L2 且 L2 可 PASS（gw_scheme=http 经网关口径），rc=0 ---
B="$TMP/st-b"; mkdir -p "$B"
cat >"$B/tests.yaml" <<EOF
tests:
  - {id: web-ok, type: http, port: $ST_PORT, path: /, expect_status: 200, gw_scheme: http}
EOF
ST_GW_HOST=127.0.0.1 ST_GW_PORT=$ST_PORT st_run_all "$B" --level all >/dev/null 2>&1; B_RC=$?
[ "$B_RC" -eq 0 ] && ok "用例B：L1 全绿 → 跑 L2 → 全过退出码 0" || bad "用例B：退出码=$B_RC（期望 0）"
stj "用例B：L2 行真实执行且 PASS（非 skip）" "$B/selftest/results.json" '
import json,os
d=json.load(open(os.environ["F"],encoding="utf-8"))
c=d["cases"]
assert [x["id"] for x in c]==["web-ok@L1","web-ok@L2"], [x["id"] for x in c]
assert c[0]["pass"] is True and c[1]["pass"] is True
assert "skip" not in str(c[1]["actual"]).lower()
assert d["summary"]=={"total":2,"pass":2,"fail":0,"skip":0}
'

# --- 用例 C：输入优先级 services.yaml > tests.yaml ---
C="$TMP/st-c"; mkdir -p "$C"
cat >"$C/services.yaml" <<EOF
services:
  web:
    instances:
      - {id: main, port: $ST_PORT}
    tests: [{type: http, path: /, expect_status: 200}]
EOF
cat >"$C/tests.yaml" <<EOF
tests:
  - {id: only-in-tests, type: http, port: $ST_PORT, expect_status: 200}
EOF
st_run_all "$C" --level L1 >/dev/null 2>&1
stj "用例C：services.yaml 优先（仅 web 行；tests.yaml 未被消费）" "$C/selftest/results.json" '
import json,os
d=json.load(open(os.environ["F"],encoding="utf-8"))
ids=[x["id"] for x in d["cases"]]
assert ids==["web/main.http[0]@L1"], ids
assert d["cases"][0]["service"]=="web" and d["cases"][0]["instance"]=="main"
assert d["summary"]=={"total":1,"pass":1,"fail":0,"skip":0}
'

# --- 用例 D：mcp-gw config.yaml（schema_version 3.x）派生 + gateway-healthz ---
D="$TMP/st-d"; mkdir -p "$D"
cat >"$D/config.yaml" <<EOF
meta: {schema_version: "3.1"}
config:
  listen: $ST_PORT
  services:
    http:
      instances:
        - {id: main,   endpoint: {port: $ST_PORT, route: /}}
        - {id: second, endpoint: {port: $ST_PORT, route: /}}
      tests: [{type: http, expect_status: 200, gw_scheme: http}]
EOF
ST_GW_HOST=127.0.0.1 ST_GW_PORT=$ST_PORT st_run_all "$D" --level all >/dev/null 2>&1
stj "用例D：config.yaml 派生（gateway-healthz + 实例展开，端口继承 endpoint）" "$D/selftest/results.json" '
import json,os
d=json.load(open(os.environ["F"],encoding="utf-8"))
c={x["id"]:x for x in d["cases"]}
assert set(c)=={"gateway-healthz@L1","gateway-healthz@L2","http/main.http[0]@L1","http/main.http[0]@L2","http/second.http[0]@L1","http/second.http[0]@L2"}, set(c)
h=c["gateway-healthz@L1"]
assert h["target"].endswith("/healthz") and str(os.environ["PORT"]) in h["target"]
assert c["http/main.http[0]@L1"]["pass"] is True and c["http/main.http[0]@L1"]["target"].endswith(":%s/" % os.environ["PORT"]), c.get("http/main.http[0]@L1")
assert c["http/second.http[0]@L1"]["pass"] is True, c.get("http/second.http[0]@L1")
'

echo "==== 结果：PASS=$PASS FAIL=$FAIL ===="
[ "$FAIL" -eq 0 ]
