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
assert dsh["dsh"]["compose"] == "devbox" and dsh["dsh"]["container"] == "devbox-dsh", dsh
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
# 桩 selftest-lib：回显并记录透传参数（ST_LOG）；返回码由 ST_RC_FILE 控制
# （SV-4 升级状态机两态测试：L1 绿=0 / 红=1；缺省 0）
cat > "$F/bin/selftest-lib.sh" <<'EOF'
st_run_all() {
    echo "ST_RUN_ALL $*" >> "${ST_LOG:-/dev/null}"
    echo "ST_RUN_ALL $*"
    if [ -n "${ST_RC_FILE:-}" ] && [ -f "$ST_RC_FILE" ]; then
        rc="$(cat "$ST_RC_FILE")"
        return "$rc"
    fi
    return 0
}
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
# SV-4：ps -q 定位容器（兼容 compose -p <proj> ps -q <svc> 形态——逐参数扫描）
prev=""
for a in "$@"; do
    if [ "$prev" = "ps" ] && [ "$a" = "-a" ]; then echo "guard-ctr-id"; exit 0; fi   # v27.1 W2② 口径一：出生标签扫描
    if [ "$prev" = "ps" ] && [ "$a" = "-q" ]; then echo "fake-ctr-id"; exit 0; fi
    prev="$a"
done
if [ "$1" = "inspect" ] && [ "$2" = "-f" ]; then
    # SV-4：svc_current_digest/svc_snapshot_save 走此路径——返回 current-digest 文件内容
    cat "$(dirname "${BASH_SOURCE[0]}")/current-digest" 2>/dev/null; exit 0
fi
if [ "$1" = "inspect" ] && [ "$2" = "--format" ]; then
    # v27.1 W2②：svc_guard_project 走此路径——口径一（出生标签）读 guard-labels，口径二读 compose-label
    case "$3" in
        *config_files*) cat "$(dirname "${BASH_SOURCE[0]}")/guard-labels" 2>/dev/null; exit 0 ;;
        *)              cat "$(dirname "${BASH_SOURCE[0]}")/compose-label" 2>/dev/null; exit 0 ;;
    esac
fi
if [ "$1" = "inspect" ]; then echo "running"; exit 0; fi
if [ "$1" = "manifest" ]; then
    # SV-4：svc_remote_digest 走此路径——返回 remote-digest 文件内容（manifest inspect -v JSON）
    cat "$(dirname "${BASH_SOURCE[0]}")/remote-digest" 2>/dev/null; exit 0
fi
exit 0
EOF
chmod 755 "$TMP/fakebin/docker"
printf 'projx\n' > "$TMP/fakebin/compose-label"   # W2② 守卫默认现役标签=projx（与 fixture meta.project 一致）
printf '%s\n' "$F/compose.yml|projx|web-ctr" > "$TMP/fakebin/guard-labels"   # W2② 口径一默认出生标签=本目录 projx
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


echo "==== ⑩ svc upgrade 状态机：无标记两态 / all 空转 / --check 拉标记 ===="
A64="sha256:$(printf 'a%.0s' $(seq 1 64))"
B64="sha256:$(printf 'b%.0s' $(seq 1 64))"
C64="sha256:$(printf 'c%.0s' $(seq 1 64))"
printf '%s\n' "$A64" > "$TMP/fakebin/current-digest"
rm -f "$F/available-upgrade.json" "$F/.env"
rm -rf "$F/installer-snapshots"
svc web upgrade > "$TMP/up1.out" 2>&1; [ $? -ne 0 ] && ok "无标记且 .env 无 DEPLOY_IMAGE → rc≠0" || bad "无标记无 DEPLOY_IMAGE 应失败"
has "指引 svc upgrade --check 自备份仓拉取" "$TMP/up1.out" "svc upgrade --check"
printf 'DEPLOY_IMAGE=registry.example/web:stable\n' > "$F/.env"
printf '{"schemaVersion":2,"Descriptor":{"digest":"%s"}}\n' "$A64" > "$TMP/fakebin/remote-digest"
svc web upgrade > "$TMP/up2.out" 2>&1; [ $? -eq 0 ] && ok "无标记+远端 digest 一致 → rc=0 已是最新" || bad "一致兜底应成功"
has "输出远端一致判定" "$TMP/up2.out" "远端 digest 一致"
printf '{"schemaVersion":2,"Descriptor":{"digest":"%s"}}\n' "$B64" > "$TMP/fakebin/remote-digest"
svc web upgrade > "$TMP/up3.out" 2>&1; [ $? -ne 0 ] && ok "无标记+远端 digest 不一致 → rc≠0 告警存在更新" || bad "不一致兜底应失败"
has "告警存在更新（当前≠远端）" "$TMP/up3.out" "存在更新"
lacks "不一致路径不触碰 .env（未升级）" "$TMP/up3.out" "升级完成"
svc all upgrade > "$TMP/up4.out" 2>&1; [ $? -eq 0 ] && ok "all 无标记 → 空转 rc=0" || bad "all 无标记应成功空转"
has "all 空转提示" "$TMP/up4.out" "无 available-upgrade 标记——已是最新"
printf '{"service":"web","current_digest":"%s","new_digest":"%s","new_tag":"v2","discovered_at":"2026-12-16T00:00:00Z"}\n' "$A64" "$C64" > "$TMP/marker-src.json"
SVC_UPGRADE_MARKER="$TMP/marker-src.json" svc all upgrade --check > "$TMP/ck1.out" 2>&1; [ $? -eq 0 ] && ok "--check（SVC_UPGRADE_MARKER 直供）→ rc=0" || bad "--check 直供应成功（$(cat "$TMP/ck1.out")）"
[ -f "$F/available-upgrade.json" ] && ok "--check 落位部署目录 available-upgrade.json" || bad "标记未落位"
has "--check 提示可执行 svc web upgrade" "$TMP/ck1.out" "可执行 svc web upgrade"
MKD="$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));d=d[0] if isinstance(d,list) else d;print(d["new_digest"])' "$F/available-upgrade.json" 2>/dev/null)"
[ "$MKD" = "$C64" ] && ok "落位标记内容含新 digest（v2）" || bad "落位标记内容不符（$MKD）"

echo "==== ⑪ svc upgrade 有标记绿态：pull/up/L1/改 .env/快照/消费标记 ===="
rm -f "$TMP/docker.log" "$TMP/st.log"; rm -rf "$F/installer-snapshots"
ST_LOG="$TMP/st.log" svc web upgrade > "$TMP/up5.out" 2>&1; [ $? -eq 0 ] && ok "有标记 + L1 绿 → 升级成功 rc=0" || bad "有标记绿态应成功（$(cat "$TMP/up5.out")）"
has "输出升级完成摘要" "$TMP/up5.out" "升级完成"
grep -qE "ARGS=compose -p projx .* pull web" "$TMP/docker.log" && ok "升级执行 compose pull <compose名>" || bad "compose pull 未执行"
grep -qE "ARGS=compose -p projx .* up -d web" "$TMP/docker.log" && ok "升级执行 compose up -d <compose名>" || bad "compose up -d 未执行"
grep -q "ST_RUN_ALL .* --service web .* --level L1" "$TMP/st.log" && ok "升级后自动 L1 自检（--service 过滤）" || bad "L1 自检未执行"
grep -q "DEPLOY_IMAGE=registry.example/web@$C64" "$F/.env" && ok ".env DEPLOY_IMAGE 改写为 digest 锁定引用" || bad ".env 未改写（$(grep DEPLOY_IMAGE "$F/.env")）"
[ ! -f "$F/available-upgrade.json" ] && ok "绿态标记已消费（available-upgrade.json 移除）" || bad "标记未消费"
SN="$(ls -1d "$F/installer-snapshots"/*/ 2>/dev/null | wc -l)"
[ "$SN" = "1" ] && ok "升级前快照留存（1 个 installer-snapshots/<ts>）" || bad "快照数量不符（$SN）"
SNAP1="$(ls -1d "$F/installer-snapshots"/*/ | head -n1)"
grep -q "^$A64\$" "$SNAP1/digest" && ok "快照 digest 记录旧镜像" || bad "快照 digest 不符（$(cat "$SNAP1/digest")）"
[ -f "$SNAP1/env.bak" ] && ok "快照留存 .env 副本" || bad "快照缺 env.bak"

echo "==== ⑫ svc upgrade 有标记红态：L1 失败自动回滚（还原 .env + 重组旧版）===="
printf '%s\n' "$C64" > "$TMP/fakebin/current-digest"   # 模拟现役容器已是 ccc（⑪ 升级后）
printf '{"service":"web","current_digest":"%s","new_digest":"%s","new_tag":"v3","discovered_at":"2026-12-16T01:00:00Z"}\n' "$C64" "$B64" > "$F/available-upgrade.json"
echo 1 > "$TMP/st-rc"; rm -f "$TMP/docker.log" "$TMP/st.log"
ST_RC_FILE="$TMP/st-rc" svc web upgrade > "$TMP/up6.out" 2>&1; [ $? -ne 0 ] && ok "有标记 + L1 红 → rc≠0" || bad "红态应失败"
has "L1 红态自动回滚提示" "$TMP/up6.out" "L1 验证未通过"
has "回滚委托 svc rollback 链路" "$TMP/up6.out" "自动回滚"
grep -q "DEPLOY_IMAGE=registry.example/web@$C64" "$F/.env" && ok "红态 .env 还原为旧引用（回滚生效）" || bad "红态 .env 未还原（$(grep DEPLOY_IMAGE "$F/.env")）"
[ -f "$F/available-upgrade.json" ] && ok "红态标记保留（未消费，待修复后重试）" || bad "红态标记不应消费"
UPN="$(grep -cE "ARGS=compose -p projx .* up -d (--force-recreate )?web" "$TMP/docker.log")"
[ "$UPN" -ge 2 ] && ok "红态重组回旧版（up -d 执行 ≥2 次）" || bad "回滚重组未执行（up 次数 $UPN）"

echo "==== ⑬ svc rollback：最新快照定位 / digest 回滚 / L1 验证 / 无快照指引 ===="
rm -f "$TMP/docker.log" "$TMP/st-rc" "$TMP/st.log"
ST_LOG="$TMP/st.log" svc web rollback > "$TMP/rb1.out" 2>&1; [ $? -eq 0 ] && ok "rollback 定位最新快照 → rc=0" || bad "rollback 应成功（$(cat "$TMP/rb1.out")）"
has "输出回滚完成" "$TMP/rb1.out" "回滚完成"
grep -q "DEPLOY_IMAGE=registry.example/web@$C64" "$F/.env" && ok "rollback 依据最新快照 digest 还原 .env" || bad "rollback .env 不符（$(grep DEPLOY_IMAGE "$F/.env")）"
grep -qE "ARGS=compose -p projx .* up -d --force-recreate web" "$TMP/docker.log" && ok "rollback 重组容器（up -d --force-recreate）" || bad "rollback 未重组容器"
grep -q "ST_RUN_ALL .* --service web .* --level L1" "$TMP/st.log" && ok "rollback 后 L1 验证" || bad "rollback L1 未执行"
mv "$F/installer-snapshots" "$TMP/snaps-bak"
svc web rollback > "$TMP/rb2.out" 2>&1; [ $? -ne 0 ] && ok "无快照 → rc≠0（指引性退出）" || bad "无快照应失败"
has "无快照指引 install.sh --action rollback" "$TMP/rb2.out" "install.sh --action rollback"
mv "$TMP/snaps-bak" "$F/installer-snapshots"

echo "==== ⑭ selftest available_upgrade 注入 + 横幅渲染条件 ===="
# 真实 selftest-lib + fixture 部署目录带 available-upgrade 标记 → results.json 注入 available_upgrade
mkdir -p "$TMP/st-run"
cat > "$TMP/st-run/services.yaml" <<'EOF'
meta: {project: projx}
services:
  web:
    container: web-ctr
    compose: web
    port: 8080
    level: L1
    help: web（fixture）
    tests: [{type: mcp, id: mcp-sem}]
EOF
printf 'DEPLOY_IMAGE=registry.example/web:stable\n' > "$TMP/st-run/.env"
printf '{"service":"web","current_digest":"%s","new_digest":"%s","new_tag":"v2","discovered_at":"2026-12-16T00:00:00Z"}\n' "$A64" "$C64" > "$TMP/st-run/available-upgrade.json"
( cd /tmp && bash -c '. "'"$COMMON"'/selftest-lib.sh"; st_run_all "'"$TMP"'/st-run" --level L1 --project projx' >/dev/null 2>&1 )
RJ="$TMP/st-run/selftest/results.json"
python3 - "$RJ" <<'PY' && ok "selftest 注入 available_upgrade（service/new_tag/discovered_at）" || bad "available_upgrade 未注入或内容不符"
import json, sys
d = json.load(open(sys.argv[1]))
au = d.get("available_upgrade")
assert au, d
assert au["service"] == "web" and au["new_tag"] == "v2" and au["discovered_at"] == "2026-12-16T00:00:00Z", au
PY
rm -f "$TMP/st-run/available-upgrade.json"
( cd /tmp && bash -c '. "'"$COMMON"'/selftest-lib.sh"; st_run_all "'"$TMP"'/st-run" --level L1 --project projx' >/dev/null 2>&1 )
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert "available_upgrade" not in d, d' "$RJ" \
  && ok "无标记 → results.json 不注入 available_upgrade" || bad "无标记不应注入"
TPL="$REPO_ROOT/solutions/devbox-gw/deploy/templates/selftest.html.tmpl"
grep -q 'id="available-upgrade"' "$TPL" && grep -q 'available-upgrade" class="banner ok" hidden' "$TPL" \
  && ok "模板含 #available-upgrade 横幅位且默认 hidden（无标记不渲染）" || bad "模板横幅位缺失"
grep -qF '可用升级：服务' "$TPL" && grep -qF 'au.new_tag' "$TPL" && grep -qF 'au.discovered_at' "$TPL" \
  && ok "横幅渲染条件：available_upgrade 存在 → 渲染服务/新版本/发现时间" || bad "横幅渲染字段缺失"
grep -qF 'up.hidden=false' "$TPL" && grep -qF 'd.available_upgrade' "$TPL" \
  && ok "横幅仅在 results.available_upgrade 存在时点亮（up.hidden=false）" || bad "点亮条件缺失"

echo "==== ⑮ W2② 防回归：gen --project 落 meta / 守卫拒错项目 / 目标项目一致性 ===="
# ① gen-services.py --project 必须落 meta.project（v27.1：曾硬编码 solution 名不随 --project）
python3 "$COMMON/gen-services.py" "$REPO_ROOT/solutions/devbox-ssh/deploy/templates/compose.yml.tmpl" \
    "$REPO_ROOT/solutions/devbox-ssh/deploy/questions.yaml" --solution devbox-ssh \
    --env-file "$G/.env" --project v271-devbox-ssh --out "$TMP/pj.yaml" >/dev/null 2>&1 \
  && ok "gen --project 派生退出 0" || bad "gen --project 派生失败"
python3 -c 'import sys,yaml; assert yaml.safe_load(open(sys.argv[1]))["meta"]["project"]=="v271-devbox-ssh"' "$TMP/pj.yaml" \
  && ok "gen --project 落 meta.project=v271-devbox-ssh" || bad "meta.project 未落 --project 值"
python3 "$COMMON/gen-services.py" "$REPO_ROOT/solutions/devbox-ssh/deploy/templates/compose.yml.tmpl" \
    "$REPO_ROOT/solutions/devbox-ssh/deploy/questions.yaml" --solution devbox-ssh \
    --env-file "$G/.env" --out "$TMP/pj0.yaml" >/dev/null 2>&1
python3 -c 'import sys,yaml; assert "project" not in (yaml.safe_load(open(sys.argv[1])).get("meta") or {})' "$TMP/pj0.yaml" \
  && ok "gen 无 --project/无 env → 不落臆造项目名（回退链交 svc 解析）" || bad "无参 gen 不应臆造项目名"
# ② svc_guard_project：现役容器标签 ≠ 目标项目 → 拒绝执行（rc 64），compose up 不得发出
printf 'other-live-proj\n' > "$TMP/fakebin/compose-label"
rm -f "$TMP/docker.log"
svc web deploy </dev/null > "$TMP/gj1.out" 2>&1; [ $? -ne 0 ] && ok "现役标签≠目标项目 → deploy 拒绝 rc≠0" || bad "守卫未拒绝错项目部署（$(cat "$TMP/gj1.out")）"
has "拒绝提示目标/现役项目" "$TMP/gj1.out" "现役项目 [other-live-proj] ≠ svc 目标项目 [projx]"
lacks "拒绝后未发出 compose up" "$TMP/docker.log" "compose -p"
# ③ SVC_PROJECT 显式覆盖被守卫尊重（覆盖值≠现役标签同样拒绝）
SVC_PROJECT=v271-override svc web deploy </dev/null > "$TMP/gj2.out" 2>&1; [ $? -ne 0 ] \
  && ok "SVC_PROJECT 覆盖 ≠ 现役标签 → 同样拒绝" || bad "SVC_PROJECT 覆盖未被守卫校验"
has "拒绝提示按覆盖值比对" "$TMP/gj2.out" "≠ svc 目标项目 [v271-override]"
# ④ 现役标签==目标项目 → 放行且 compose 目标=部署项目（dry-run 口径：目标 project==部署 project）
printf 'projx\n' > "$TMP/fakebin/compose-label"
rm -f "$TMP/docker.log"
svc web deploy </dev/null > "$TMP/gj3.out" 2>&1; [ $? -eq 0 ] && ok "现役标签==目标项目 → deploy 放行 rc=0" || bad "标签一致应放行（$(cat "$TMP/gj3.out")）"
grep -qE "ARGS=compose -p projx .* up -d( --force-recreate)? web" "$TMP/docker.log" && ok "放行后 compose 目标 project=meta.project（projx）" || bad "放行后 compose -p 目标不符（$(grep 'compose -p' "$TMP/docker.log" | head -1)）"
# ⑤ 真实五方案派生：--project 链路全过（防单方案回归）
GEN_PJ_OK=1
for s in devbox-ssh devbox-dsh devbox-gw magpie-gw mcp-gw; do
    CFG=""
    [ "$s" = "mcp-gw" ] && CFG="--config $REPO_ROOT/solutions/mcp-gw/config/mcp-gw.example.yaml"
    # shellcheck disable=SC2086
    python3 "$COMMON/gen-services.py" "$REPO_ROOT/solutions/$s/deploy/templates/compose.yml.tmpl" \
        "$REPO_ROOT/solutions/$s/deploy/questions.yaml" --solution "$s" \
        --env-file "$G/.env" $CFG --project "pj-$s" --out "$TMP/pj-$s.yaml" >/dev/null 2>&1 || GEN_PJ_OK=0
done
[ "$GEN_PJ_OK" = "1" ] && ok "五方案 --project 派生全过" || bad "五方案 --project 派生存在失败"
for s in devbox-ssh devbox-dsh devbox-gw magpie-gw mcp-gw; do
    python3 -c "import sys,yaml; assert yaml.safe_load(open(sys.argv[1]))['meta']['project']=='pj-$s'" "$TMP/pj-$s.yaml" \
      || bad "$s meta.project 不符"
done

# ⑥ v27.1 真机复验追加：W2① 参数化容器名 + 守卫出生标签口径（services.yaml 落字面量曾致守卫静默失效）
echo "==== ⑯ W2①×W2② 容器名参数化：gen 解析真名 / 守卫出生标签口径 ===="
printf 'DEPLOY_CONTAINER_NAME=ctr-from-env\n' > "$TMP/env-cn"
python3 "$COMMON/gen-services.py" "$REPO_ROOT/solutions/devbox-ssh/deploy/templates/compose.yml.tmpl" \
    "$REPO_ROOT/solutions/devbox-ssh/deploy/questions.yaml" --solution devbox-ssh \
    --env-file "$TMP/env-cn" --project pj-cn --out "$TMP/cn1.yaml" >/dev/null 2>&1
python3 -c 'import sys,yaml; assert yaml.safe_load(open(sys.argv[1]))["services"]["devbox-ssh"]["container"]=="ctr-from-env"' "$TMP/cn1.yaml" \
  && ok "gen：${DEPLOY_CONTAINER_NAME:-…} 形态按 env 解析为真名（ctr-from-env）" || bad "gen 未按 env 解析容器名"
python3 "$COMMON/gen-services.py" "$REPO_ROOT/solutions/devbox-ssh/deploy/templates/compose.yml.tmpl" \
    "$REPO_ROOT/solutions/devbox-ssh/deploy/questions.yaml" --solution devbox-ssh \
    --env-file "$G/.env" --project pj-cn2 --out "$TMP/cn2.yaml" >/dev/null 2>&1
python3 -c 'import sys,yaml; assert yaml.safe_load(open(sys.argv[1]))["services"]["devbox-ssh"]["container"]=="devbox-ssh"' "$TMP/cn2.yaml" \
  && ok "gen：env 未设变量 → 回落 compose 缺省名 devbox-ssh（绝不落字面量）" || bad "gen 落了字面量或缺省回落错误"
# ② 守卫口径一：出生标签 config_files 指向本目录但项目≠目标 → 拒绝（不受 container 名形态影响）
printf '%s\n' "$F/compose.yml|rogue-live|web-ctr" > "$TMP/fakebin/guard-labels"
rm -f "$TMP/docker.log"
svc web undeploy --yes </dev/null > "$TMP/gj4.out" 2>&1; [ $? -ne 0 ] \
  && ok "出生标签（config_files=本目录）项目≠目标 → undeploy 拒绝 rc≠0" || bad "口径一守卫未拒绝（$(cat "$TMP/gj4.out")）"
has "拒绝文案含目标/现役项目" "$TMP/gj4.out" "≠ svc 目标项目 [projx]"
lacks "拒绝后未发出 compose rm" "$TMP/docker.log" "rm -sf"
# ③ 出生目录非本目录 → 口径一不误伤；口径二标签一致 → 放行
printf '%s\n' "/elsewhere/compose.yml|rogue-live|web-ctr" > "$TMP/fakebin/guard-labels"
rm -f "$TMP/docker.log"
svc web undeploy --yes </dev/null > "$TMP/gj5.out" 2>&1; [ $? -eq 0 ] \
  && ok "出生目录非本目录不误伤 + 口径二一致 → 放行 rc=0" || bad "口径一误伤他目录容器（$(cat "$TMP/gj5.out")）"
grep -qE "ARGS=compose -p projx .* rm -sf web" "$TMP/docker.log" && ok "放行后 compose rm 目标=meta.project" || bad "放行后 compose 目标不符"

echo ""
[ "$FAIL" = "0" ] || exit 1
exit 0
