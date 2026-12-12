#!/usr/bin/env bats
# devbox-stack kit 单测（IMG-LAYER-002 · E2-A3）
# 原则：不拉镜像、不建容器——只验 config 渲染逻辑与 manifest/compose 契约。

KIT_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
REPO_ROOT="$(git -C "${KIT_DIR}" rev-parse --show-toplevel 2>/dev/null)"
[ -n "${REPO_ROOT}" ] || REPO_ROOT="$(cd "${KIT_DIR}/../.." && pwd)"
RUNAS="--user $(id -u):$(id -g)"   # 产物落盘为宿主用户属主（root 容器写 600 文件会让宿主读不了）
T="$(mktemp -d)"

setup() {
  export VALUES_FILE="${T}/values.yaml"
  mkdir -p "${T}/work"   # 预建挂载点（docker bind 自动建目录会落 root 属主，非 root 容器写不进）
}

teardown() { rm -rf "${T}"; }

@test "S1 manifest 可解析且引用方案存在" {
  python3 - "${REPO_ROOT}/solutions/devbox-stack/manifest.yaml" "${REPO_ROOT}" <<'PY'
import sys, yaml, os
m = yaml.safe_load(open(sys.argv[1]))
root = sys.argv[2]
assert m["stack"] == "devbox-stack"
for name, svc in m["services"].items():
    p = os.path.join(root, svc["compose"])
    assert os.path.isfile(p), f"{name}: compose 不存在 {p}"
    assert os.path.isdir(os.path.join(root, "solutions", svc["solution"])), f"{name}: 方案目录缺失"
print("ok")
PY
}

@test "S2 config 缺 TS_AUTHKEY → FATAL 退出非零" {
  cat > "${VALUES_FILE}" <<'EOF'
LAN_IP: 10.0.0.5
EOF
  run docker run --rm ${RUNAS} -v "${T}/work:/stack/work" -v "${T}:/stack/values:ro" \
    -e VALUES_FILE=/stack/values/values.yaml \
    devbox-stack:kit config
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"TS_AUTHKEY"* ]]
}

@test "S3 config 正常渲染：.env 600 + magpie-gw 材料 + 摘要 JSON" {
  cat > "${VALUES_FILE}" <<'EOF'
TS_AUTHKEY: tskey-auth-fake-test-only
LAN_IP: 10.0.0.5
WEB_KEY: webkey-e2e-0123456789abcdef
EOF
  run docker run --rm ${RUNAS} -v "${T}/work:/stack/work" -v "${T}:/stack/values:ro" \
    -e VALUES_FILE=/stack/values/values.yaml \
    devbox-stack:kit config
  [ "${status}" -eq 0 ]
  [ -f "${T}/work/.env" ]
  [ "$(stat -c %a "${T}/work/.env")" = "600" ]
  [ -f "${T}/work/magpie-gw/docker-compose.yml" ]
  [ -d "${T}/work/magpie-gw/caddy" ]
  grep -q "^TS_AUTHKEY=tskey-auth-fake-test-only" "${T}/work/.env"
  grep -q "^WEB_KEY=webkey-e2e-0123456789abcdef" "${T}/work/.env"
  grep -q '"status": "configured"' "${T}/work/config-summary.json"
}

@test "S4 config 自动生成缺省 key（GK_DEPLOY deploy- 前缀）" {
  cat > "${VALUES_FILE}" <<'EOF'
TS_AUTHKEY: tskey-auth-fake-test-only
LAN_IP: 10.0.0.5
EOF
  run docker run --rm ${RUNAS} -v "${T}/work:/stack/work" -v "${T}:/stack/values:ro" \
    -e VALUES_FILE=/stack/values/values.yaml \
    devbox-stack:kit config
  [ "${status}" -eq 0 ]
  grep -qE '^GK_DEPLOY=deploy-[A-Za-z0-9]{24}$' "${T}/work/.env"
  grep -qE '^WEB_KEY=web-[A-Za-z0-9]{24}$' "${T}/work/.env"
}

@test "S5 deploy 缺 .env → FATAL" {
  mkdir -p "${T}/empty"
  run docker run --rm -v "${T}/empty:/stack/work" devbox-stack:kit deploy
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"config"* ]]
}
