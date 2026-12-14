#!/usr/bin/env bats
# =============================================================================
# config-gov.bats —— mcp-suite 三层配置治理（宿主侧工具链：validate/init/migrate/render 门禁）
# 前置：宿主 python3 + PyYAML；CWD = solutions/mcp-suite（CI test job 已 cd repo 根，用例内自行 cd）
# =============================================================================
T="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
cd "$T"

@test "validate 正例：CI fixture（三层 schema 2.0）通过" {
  run bash tools/validate-config.sh tests/fixtures/mcp-suite.ci.yaml
  [ "$status" -eq 0 ]
  [[ "$output" == *"PASS"* ]]
}

@test "validate 反例：坏引用/占位凭证/非法端口逐条列出并拒绝" {
  python3 - <<'PY'
import yaml
doc = yaml.safe_load(open("tests/fixtures/mcp-suite.ci.yaml"))
doc["config"]["listen"] = 0
doc["config"]["endpoints"].append({"service": "nosuch", "instance": "x", "port": 9199})
doc["config"]["services"]["gerrit"]["instances"][0]["http_password"] = "<请填写>"
yaml.safe_dump(doc, open("/tmp/mcp-suite-bad.yaml", "w"), allow_unicode=True)
PY
  run bash tools/validate-config.sh /tmp/mcp-suite-bad.yaml
  [ "$status" -eq 1 ]
  [[ "$output" == *"config.listen 非法"* ]]
  [[ "$output" == *"引用未定义服务 nosuch"* ]]
  [[ "$output" == *"为空或占位值"* ]]
}

@test "render v2 拒绝旧 schema（无 meta.schema_version）" {
  python3 - <<'PY'
import yaml
doc = yaml.safe_load(open("tests/fixtures/mcp-suite.ci.yaml"))
old = {"meta": {"host": "h", "ip": "1.2.3.4", "listen": doc["config"]["listen"]},
       "services": doc["config"]["services"], "endpoints": doc["config"]["endpoints"]}
yaml.safe_dump(old, open("/tmp/mcp-suite-old.yaml", "w"), allow_unicode=True)
PY
  run python3 tools/render-config.py /tmp/mcp-suite-old.yaml /tmp/mcp-suite-rc-old
  [ "$status" -ne 0 ]
  [[ "$output" == *"migrate"* ]]
}

@test "init 交互生成：管道喂答案产出三层骨架并自动校验" {
  printf '\n\n9999\n\nn\ny\ny\ny\n\n\n\n\n\n\n\n\n\n' | bash tools/init-config.sh --out /tmp/mcp-suite-init.yaml
  [ -f /tmp/mcp-suite-init.yaml ]
  python3 - <<'PY'
import sys, yaml
d = yaml.safe_load(open("/tmp/mcp-suite-init.yaml"))
assert d["meta"]["schema_version"] == "2.0"
assert d["config"]["listen"] == 9999
assert "gerrit" not in d["config"]["services"]          # 管道第 5 个回答 n = 不启用 gerrit
assert d["runtime"]["updated"] and "endpoints_health" in d["runtime"]
PY
}

@test "migrate：旧 schema 平移为三层且内容无损" {
  bash tools/init-config.sh --migrate --out /tmp/mcp-suite-mig.yaml /tmp/mcp-suite-old.yaml
  python3 - <<'PY'
import yaml
old = yaml.safe_load(open("/tmp/mcp-suite-old.yaml"))
new = yaml.safe_load(open("/tmp/mcp-suite-mig.yaml"))
assert new["meta"]["schema_version"] == "2.0"
assert new["config"]["listen"] == old["meta"]["listen"]
assert new["config"]["services"] == old["services"]
assert new["config"]["endpoints"] == old["endpoints"]
assert set(new["runtime"].keys()) == {"updated", "image_resolved", "last_deploy", "endpoints_health"}
PY
}

@test "deploy-up 拒绝：校验失败的备份快照不可部署（--from-backup 干跑语义）" {
  # 直接以反例文件验证 fetch --file 落位 + validate 拦截链路（不触发真实部署）
  run bash tools/fetch-config.sh --file /tmp/mcp-suite-bad.yaml
  [ "$status" -eq 0 ]
  run bash tools/validate-config.sh deploy/config-from-backup.yaml
  [ "$status" -eq 1 ]
}

# ---------- BK-05 备份库正源收敛 ----------
@test "BK-05: backup/fetch 薄壳走 common 正源——无内联 API 直写，DRY_RUN 干跑绿" {
  ! grep -q 'api.github.com' tools/backup-config.sh tools/fetch-config.sh
  run env DRY_RUN=1 GH_TOKEN=dummy bash tools/fetch-config.sh
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"* ]]
  run env DRY_RUN=1 GH_TOKEN=dummy bash tools/backup-config.sh tests/fixtures/mcp-suite.ci.yaml
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"* ]]
  [[ "$output" == *"RSZ-ci-runner-"* ]]
}
@test "BK-03: 方案侧运行时无 BK_KEEP 覆写（统一走默认 5；保留口径见 docs/02 §7.2 第 6 条）" {
  ! grep -rq 'BK_KEEP' tools/
}
