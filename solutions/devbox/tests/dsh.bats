#!/usr/bin/env bats
# =============================================================================
# dsh.bats —— v11 D1/B4：DSH 插件安装链路冒烟（DS 系列）
# 运行：tests/run-tests.sh <容器> dsh.bats（容器内执行；需要 ENABLE_DSH=1 的容器）
# 口径：面板安装 E2E 需真实面板会话 → 显式 SKIP；权限/落盘/硬链为容器内可验证项。
# =============================================================================
setup() {
  HOME_DEV=/home/dev
  PROFILE="$HOME_DEV/.dsh/profiles/web"
  REG="$(sed -n 's/^registry=//p' "$HOME_DEV/.npmrc" 2>/dev/null | head -1)"
  REG="${REG:-https://registry.npmmirror.com}"
}

@test "DS1 Given dsh-plugin-doctor.sh When 运行 Then 退出 0 且各节齐全" {
  command -v dsh-plugin-doctor.sh >/dev/null 2>&1 || skip "doctor 未随镜像（旧镜像）"
  out=$(dsh-plugin-doctor.sh 2>&1)
  [ "$(printf '%s' "$out" | grep -c '^── ')" -ge 5 ]
  printf '%s' "$out" | grep -q "结论指引"
}

@test "DS2 Given 启动守卫 When 查 web 档案属主 Then 全部为 dev（根因③守卫生效）" {
  [ -d "$PROFILE" ] || skip "web 档案不存在（ENABLE_DSH=0 或未播种）"
  local bad; bad=$(find "$PROFILE" ! -user dev 2>/dev/null | wc -l)
  [ "$bad" = 0 ]
}

@test "DS3 Given DSH 档案 When 校验依赖落盘 Then @deepseek-ai 核心包存在且版本与清单一致" {
  local pj="$PROFILE/package.json"
  [ -f "$pj" ] || skip "web 档案 package.json 缺失"
  python3 - "$pj" <<'PY'
import json, os, sys
pkg=json.load(open(sys.argv[1]))
deps=pkg.get('dependencies',{})
core=[k for k in deps if k.startswith('@deepseek-ai/')]
assert core, "无 @deepseek-ai 核心依赖"
miss=0; checked=0
for name,ver in deps.items():
    if str(ver).startswith(('github:','https://','git+','http://')):
        continue  # URL 型依赖清单值为链接非版本号，落盘校验不适用
    d=f"/home/dev/.dsh/profiles/web/node_modules/{name}/package.json"
    if not os.path.isfile(d):
        print(f"MISS {name}"); miss+=1; continue
    got=json.load(open(d)).get('version','')
    assert got==str(ver).lstrip('^~ '), f"{name} 版本不一致 清单={ver} 落盘={got}"
    checked+=1
print(f"checked={checked} miss={miss}")
assert miss==0, f"{miss} 个依赖未落盘（安装中断残留？跑 dsh-plugin-doctor.sh §3）"
PY
}

@test "DS4 Given 构建产物 When 扫官方源硬链 Then 档案 package.json 无官方硬链 且 npmrc 与源策略一致" {
  # 构建产物：档案 package.json 禁止官方源硬链
  ! grep -qs "registry.npmjs.org" "$PROFILE/package.json"
  # profile/.npmrc 与 ~/.npmrc 为运行期源策略动态写入（official 模式合法含官方源），
  # 故断言与 source-policy.env 决策一致
  local SP_REG; SP_REG=$(sed -n 's/^SOURCE_NPM_REGISTRY="\(.*\)"$/\1/p' /var/lib/devbox/source-policy.env 2>/dev/null | head -1)
  [ -n "$SP_REG" ] || skip "source-policy.env 缺失（源策略模块未运行）"
  if [ -f "$PROFILE/.npmrc" ]; then
    grep -qs "$SP_REG" "$PROFILE/.npmrc" || { echo "profile .npmrc 与源策略决策=$SP_REG 不一致"; return 1; }
  fi
  grep -qs "$SP_REG" "$HOME_DEV/.npmrc" 2>/dev/null || { echo "~/.npmrc 与源策略决策=$SP_REG 不一致"; return 1; }
}

@test "DS5 Given 安装守卫 When 查残留 Then 无超时 .tmp*/.staging 目录（根因③）" {
  [ -d "$PROFILE/node_modules" ] || skip "无 node_modules（未播种）"
  local n; n=$(find "$PROFILE/node_modules" -maxdepth 2 \( -name '.tmp*' -o -name '*.staging' \) 2>/dev/null | wc -l)
  [ "$n" = 0 ]
}

@test "DS6 Given 面板安装 E2E When 真面板装插件 Then 落盘且 dsh web 重载可加载（需真实面板会话）" {
  [ "${DSH_E2E:-}" = "1" ] || skip "面板安装 E2E 需真实面板会话（CI 沙箱不可执行，SKIP；真机按 REAL-HOST.md R13 + troubleshooting.md 四步归因执行）"
  skip "真机执行路径占位：面板安装 → DS3/DS5 复查 → dsh web 重载插件列表"
}
