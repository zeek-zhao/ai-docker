#!/usr/bin/env bats
# =============================================================================
# config-gov.bats —— mcp-gw 配置治理测试（v3 配置链全环节，本地纯函数，不触网不依赖容器）
#   b1 渲染器：fixture → Caddyfile/实例配置/supervisor 产物结构
#   b2 校验器：占位符拦截 + 合法配置放行
#   b3 旧快照迁移：2.0 → v3 + 迁移产物可校验
#   b4 备份仓工具：bk_pick_latest 排序语义
#   b5 verify 引擎：HTTP 探针（PASS/FAIL 双向）
#   b6 入口/外壳语法
# =============================================================================
setup() {
  # 兼容 bats 1.2–1.11：优先入口注入（run-tests.sh），否则按测试文件路径推导，再退 cwd
  ROOT="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
  ROOT="${ROOT%/solutions/mcp-gw}/solutions/mcp-gw"   # 兜底 $0 指向 bats 内部时回正
  [ -d "$ROOT" ] || ROOT="$PWD"
  FIX="${FIX:-$ROOT/tests/fixtures}"
  T="/tmp/mcp-gw-bats-$$"
  mkdir -p "$T"
}
teardown() { rm -rf "$T"; pkill -f "http.server 1813" 2>/dev/null; return 0; }

# ---------- b1 渲染器 ----------
@test "render: v3 fixture 渲染出实例目录/Caddyfile 路由/supervisor 配置" {
  run python3 "$ROOT/tools/render-config.py" "$FIX/mcp-gw.tiny.yaml" "$T/render"
  [ "$status" -eq 0 ]
  [ -d "$T/render/instances/github-site-a" ]
  grep -q 'handle /mcp/github-site-a' "$T/render/caddy/Caddyfile"
  grep -q '\[program:mcp-github-site-a\]' "$T/render/supervisor/conf.d/mcp.conf"
  grep -q 'supergateway --stdio' "$T/render/supervisor/conf.d/mcp.conf"
  [ -f "$T/render/instances/github-site-a/mcp.config.json" ]
}
@test "render: 实例配置含凭证与 base_url（JSON 可解析）" {
  python3 "$ROOT/tools/render-config.py" "$FIX/mcp-gw.tiny.yaml" "$T/render" >/dev/null
  run python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert "<API token>" in json.dumps(d), d' "$T/render/instances/github-site-a/mcp.config.json"
  [ "$status" -eq 0 ]
}
@test "render: https 时 Caddyfile 带 tls internal" {
  python3 "$ROOT/tools/render-config.py" "$FIX/mcp-gw.tiny.yaml" "$T/render" >/dev/null
  grep -q 'tls internal' "$T/render/caddy/Caddyfile"
}

# ---------- b2 校验器 ----------
@test "validate: 占位符凭证被拦截（exit 1 且列出 FAIL）" {
  run bash "$ROOT/tools/validate-config.sh" "$FIX/mcp-gw.tiny.yaml"
  [ "$status" -eq 1 ]
  [[ "$output" == *"占位符"* ]]
}
@test "validate: 凭证替换为真实形态后 PASS" {
  sed 's|<API token>|ghp_fakeok1234567890abcdef|' "$FIX/mcp-gw.tiny.yaml" > "$T/ok.yaml"
  run bash "$ROOT/tools/validate-config.sh" "$T/ok.yaml"
  [ "$status" -eq 0 ]
}
@test "validate: 端口冲突被拦截（两实例同 port）" {
  sed 's|<API token>|ghp_fakeok1234567890abcdef|' "$FIX/mcp-gw.tiny.yaml" > "$T/dup.yaml"
  python3 - "$T/dup.yaml" <<'PYEOF'
import sys, yaml, copy
p = sys.argv[1]
d = yaml.safe_load(open(p))
gh = d["config"]["services"]["github"]
second = copy.deepcopy(gh["instances"][0])
second["id"] = "site-b"
second["endpoint"]["route"] = "/mcp/github-site-b"
gh["instances"].append(second)
yaml.safe_dump(d, open(p, "w"), allow_unicode=True, sort_keys=False)
PYEOF
  run bash "$ROOT/tools/validate-config.sh" "$T/dup.yaml"
  [ "$status" -eq 1 ]
}

# ---------- b3 旧快照迁移 ----------
@test "init --from-legacy: 2.0 快照迁移为 v3 并通过校验" {
  run bash "$ROOT/tools/init-config.sh" --from-legacy --out "$T/migrated.yaml" "$FIX/legacy-2.0.tiny.yaml"
  [ "$status" -eq 0 ]
  # v3 迁移设计：端口不保真（port_cursor 自 9101 全局重分配，见 init-config.py migrate），route/transport 保真
  run python3 -c 'import yaml,sys; d=yaml.safe_load(open(sys.argv[1])); assert d["meta"]["schema_version"]=="3.0"; svc=d["config"]["services"]["github"]["instances"][0]; assert svc["endpoint"]["port"]==9101; assert svc["endpoint"]["route"]; assert svc["endpoint"]["transport"]; assert svc["tests"]' "$T/migrated.yaml"
  [ "$status" -eq 0 ]
  sed 's|<API token>|ghp_fakeok1234567890abcdef|' "$T/migrated.yaml" > "$T/migrated-ok.yaml"
  run bash "$ROOT/tools/validate-config.sh" "$T/migrated-ok.yaml"
  [ "$status" -eq 0 ]
}

# ---------- b4 备份仓工具 ----------
@test "backup-lib: bk_pick_latest 选出时间戳最新项" {
  run bash -c "_l='$ROOT/../../common/backup-lib.sh'; [ -f \"\$_l\" ] || _l=/kit/common/backup-lib.sh; source \"\$_l\"; bk_pick_latest '[{\"name\":\"MCPGW-h-20261210-0900.yaml\"},{\"name\":\"MCPGW-h-20261212-1130.yaml\"},{\"name\":\"MCPGW-h-20261211-1000.yaml\"}]' 'MCPGW-' '.yaml'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"20261212-1130"* ]]
}

@test "BK-05: 备份库正源收敛——无 tools/lib 分叉副本，消费点候选链直连 common" {
  [ ! -e "$ROOT/tools/lib/backup-lib.sh" ]
  [ ! -e "$ROOT/tools/lib/config-lib.sh" ]
  ! grep -rq 'tools/lib/backup-lib' "$ROOT/tools/" "$ROOT/tests/"
  run bash -c "_l='$ROOT/../../common/backup-lib.sh'; [ -f \"\$_l\" ] || _l=/kit/common/backup-lib.sh; source \"\$_l\"; type bk_push_file >/dev/null && type bk_token >/dev/null && echo OK-\$(bk_keep)"
  [ "$status" -eq 0 ]
  [[ "$output" == "OK-5" ]]
}

# ---------- BK-03 保留策略 ----------
@test "BK-03: 快照保留=5（默认）+ 同子域双主机名互不覆盖 + BK_KEEP 覆写生效" {
  run bash -c "
_l='$ROOT/../../common/backup-lib.sh'; [ -f \"\$_l\" ] || _l=/kit/common/backup-lib.sh
source \"\$_l\"
D=\$(mktemp -d); export BK_SNAPSHOT_DIR=\"\$D\"
echo a > \"\$D/a.yaml\"; echo b > \"\$D/b.yaml\"
HOSTNAME=h1 bk_snapshot_push gw \"\$D/a.yaml\" >/dev/null || exit 9
HOSTNAME=h2 bk_snapshot_push gw \"\$D/b.yaml\" >/dev/null || exit 9
[ \"\$(ls \"\$D/gw\" | sort | tr '\n' ' ')\" = 'h1 h2 ' ] || exit 8
[ -f \"\$D\"/gw/h1/*/a.yaml ] && [ -f \"\$D\"/gw/h2/*/b.yaml ] || exit 7
for i in 1 2 3 4 5 6 7; do mkdir -p \"\$D/gw/h1/20260101-00000\$i\"; echo x > \"\$D/gw/h1/20260101-00000\$i/f\"; done
bk_snapshot_prune gw h1 >/dev/null || exit 6
[ \"\$(ls \"\$D/gw/h1\" | wc -l)\" = 5 ] || { echo \"prune5 got: \$(ls \"\$D/gw/h1\" | wc -l)\"; exit 5; }
BK_KEEP=2 bk_snapshot_prune gw h1 >/dev/null || exit 4
[ \"\$(ls \"\$D/gw/h1\" | wc -l)\" = 2 ] || exit 3
echo RETAIN5-ISO-OK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RETAIN5-ISO-OK"* ]]
}
@test "BK-03: 方案侧运行时无 BK_KEEP 覆写（统一走默认 5）" {
  ! grep -rq 'BK_KEEP' "$ROOT/tools/"
}

# ---------- b5 verify 引擎（本地 HTTP）----------
@test "verify http 探针: expect_status 200 → PASS" {
  (cd "$T" && python3 -m http.server 18133 --bind 127.0.0.1 >/dev/null 2>&1 & echo $! > "$T/pid")
  for i in $(seq 1 20); do curl -s -o /dev/null http://127.0.0.1:18133/ && break; sleep 0.5; done
  printf '{"type":"http","url":"http://127.0.0.1:18133/","expect_status":200}' > "$T/p.json"
  run python3 "$ROOT/tools/verify.py" --probe-file "$T/p.json"
  kill "$(cat "$T/pid")" 2>/dev/null || true
  [ "$status" -eq 0 ]
  [[ "$output" == *"PASS"* ]]
}
@test "verify http 探针: expect_status 不符 → FAIL（exit 1）" {
  (cd "$T" && python3 -m http.server 18134 --bind 127.0.0.1 >/dev/null 2>&1 & echo $! > "$T/pid")
  for i in $(seq 1 20); do curl -s -o /dev/null http://127.0.0.1:18134/ && break; sleep 0.5; done
  printf '{"type":"http","url":"http://127.0.0.1:18134/","expect_status":500}' > "$T/p2.json"
  run python3 "$ROOT/tools/verify.py" --probe-file "$T/p2.json"
  kill "$(cat "$T/pid")" 2>/dev/null || true
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL"* ]]
}

# ---------- b6 语法 ----------
@test "入口与外壳脚本语法（bash -n）" {
  bash -n "$ROOT/entrypoint.sh"
  bash -n "$ROOT/deploy-up.sh"
  bash -n "$ROOT/tools/verify.sh"
  bash -n "$ROOT/tools/init-config.sh"
}
