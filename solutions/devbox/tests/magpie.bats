#!/usr/bin/env bats
# =============================================================================
# magpie.bats —— v11 D1/F1：Magpie 插件链路冒烟（MG 系列）
# 运行：tests/run-tests.sh <容器> magpie.bats（容器内执行；需要 ENABLE_MAGPIE=1 的容器）
# 口径：安装类 E2E（面板点更新）需要真实面板会话，CI 沙箱不可执行 → 显式 SKIP 不谎报通过。
# =============================================================================
setup() {
  HOME_DEV=/home/dev
  SKEL_MAG="$HOME_DEV/.config/magpie"
  PKG="$SKEL_MAG/plugins/package.json"
  PLUG="$SKEL_MAG/plugins.json"
  GW_KEY=""
  [ -s /var/lib/devbox/magpie-gateway-key ] && GW_KEY="$(cat /var/lib/devbox/magpie-gateway-key)"
  REG="$(sed -n 's/^registry=//p' "$HOME_DEV/.npmrc" 2>/dev/null | head -1)"
  REG="${REG:-https://registry.npmmirror.com}"
}

# ---------- MG 系列 ----------

@test "MG1 Given 源策略 When 查 registry 连通 Then 生效源可达（沙箱无出网则 SKIP）" {
  if ! curl -fsS -m 6 -o /dev/null "$REG" 2>/dev/null; then
    skip "容器无法访问 $REG（无出网环境，SKIP 不谎报）"
  fi
  curl -fsS -m 6 -o /dev/null "$REG"
}

@test "MG2 Given 插件清单 When 校验依赖落盘 Then npm 型插件 node_modules 版本与清单一致" {
  [ -f "$PKG" ] || skip "插件清单缺失（镜像未装 Magpie 插件？）"
  python3 - "$PKG" <<'PY'
import json, os, sys
pkg=json.load(open(sys.argv[1]))
deps=pkg.get('dependencies',{})
checked=miss=0
for name,ver in deps.items():
    if str(ver).startswith(('github:','https://','git+')):
        continue  # git 型落盘校验归 MG3
    pj=f"/home/dev/.config/magpie/plugins/node_modules/{name}/package.json"
    if not os.path.isfile(pj):
        print(f"MISS {name} ({ver})"); miss+=1; continue
    got=json.load(open(pj)).get('version','')
    assert got==str(ver).lstrip('^~ '), f"{name} 版本不一致 清单={ver} 落盘={got}"
    checked+=1
print(f"checked={checked} miss={miss}")
assert miss==0, f"{miss} 个 npm 型插件未落盘"
PY
}

@test "MG3 Given 构建产物 When 扫官方源硬链 Then 清单无官方硬链 且 运行期配置与源策略一致" {
  # 构建产物：清单与插件清单禁止官方源硬链
  ! grep -qs "registry.npmjs.org" "$PKG" "$PLUG"
  # ~/.npmrc / .bunfig.toml 为运行期源策略动态写入（CI 海外出网 official 模式合法含官方源），
  # 故断言与 source-policy.env 决策一致，而非硬编码"非官方"
  local SP_REG; SP_REG=$(sed -n 's/^SOURCE_NPM_REGISTRY="\(.*\)"$/\1/p' /var/lib/devbox/source-policy.env 2>/dev/null | head -1)
  [ -n "$SP_REG" ] || skip "source-policy.env 缺失（源策略模块未运行）"
  [ "$REG" = "$SP_REG" ] || { echo "~/.npmrc registry=$REG 与源策略决策=$SP_REG 不一致"; return 1; }
  grep -qs "registry = \"$SP_REG\"" "$HOME_DEV/.bunfig.toml" || { echo ".bunfig.toml 与源策略决策=$SP_REG 不一致"; return 1; }
}

@test "MG4 Given Magpie 网关 When GET /v1/models Then 返回 JSON 含 data（网关未启用则 SKIP）" {
  [ -n "$GW_KEY" ] || skip "网关 key 不存在（未启用 Magpie 或 key 未持久化）"
  out=$(curl -fsS -m 8 -H "Authorization: Bearer $GW_KEY" http://127.0.0.1:3425/v1/models 2>/dev/null) || skip "网关 3425 不可达（Magpie 未启用？）"
  printf '%s' "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert isinstance(d.get('data'),list), 'data 非数组'; print('models:',len(d['data']))"
}

@test "MG5 Given 面板升级 E2E When 真面板点更新 Then 插件更新成功且重载加载（需真实面板会话）" {
  [ "${MG_E2E:-}" = "1" ] || skip "面板升级 E2E 需真实面板会话与网络（CI 沙箱不可执行，SKIP；真机按 REAL-HOST.md R12 执行）"
  skip "真机执行路径占位：面板触发更新 → dsh-plugin-doctor/magpie 日志核查 → /v1/models 复查"
}

@test "MG6 Given 面板升级自动化 When MAGPIE_E2E_URL/KEY 与 Playwright 就绪 Then 驱动面板点更新并断言版本变化（env 缺失显式 SKIP）" {
  if [ -z "${MAGPIE_E2E_URL:-}" ] || [ -z "${MAGPIE_E2E_KEY:-}" ]; then
    skip "面板升级自动化需 MAGPIE_E2E_URL/MAGPIE_E2E_KEY（CI 缺省 SKIP；发版必测项按 REAL-HOST.md R12 人工执行并附截图）"
  fi
  command -v node >/dev/null 2>&1 || skip "无 node（镜像异常？）"
  node -e "require('playwright')" >/dev/null 2>&1 || skip "playwright 未安装（npm i -g playwright && npx playwright install chromium 后重跑；CI 缺省 SKIP）"
  MAGPIE_E2E_URL="$MAGPIE_E2E_URL" MAGPIE_E2E_KEY="$MAGPIE_E2E_KEY" node /tests/magpie-panel-update.mjs
}
