#!/usr/bin/env bash
# =============================================================================
# gen-dsh-plugin-list.sh —— 从 plugin-sources.yaml 动态生成 DSH 插件清单
# 文档编号：GD-002 配套工具 · 维护人：zeek.zhao（AI 维护） · 2026-12-03
#
# 职责（构建期执行）：
#   1) 取 DSH 版本的 cordis 依赖版本（@deepseek-ai/cordis，插件 peer 的真正目标）
#   2) 读 config/dsh/plugin-sources.yaml（只含包名/链接/可选range）
#   3) 对每个 npm 包调 plugin-version-match.sh --dsh <ver> --cordis <cordisVer>
#      → 兼容的最新版本；URL 型包原样写入；range 型按约束取
#   4) 生成 <out>/package.json（dependencies + dsh.profile.bundles）+ 版本矩阵报告
#
# 用法：
#   gen-dsh-plugin-list.sh --dsh-version <ver> [--sources <yaml>] [--out <dir>] [--strict]
#     --dsh-version  必填，DSH 版本（如 0.2.2-rc.5；跟 latest 时由构建脚本先解析出具体值）
#     --sources      默认 config/dsh/plugin-sources.yaml（相对本仓库 solutions/devbox）
#     --out          默认 /out/skel-dsh（构建期产物目录）
#     --strict       任一插件无兼容版本即 fail（默认 warn 并跳过，CI 建议开启）
#
# 设计说明：
#   - 插件 peer 目标是 cordis（核心库），不是 DSH 版本本身；DSH 版本只用于
#     「宿主白名单」型 peer 的显式命中。二者都传给匹配脚本，避免误判。
#   - 生成结果带 lock 语义：同一 DSH 版本 + 同一 sources 得到相同清单，可复现。
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DEVBOX="$(cd "$HERE/.." && pwd)"

DSH_VER=""; SOURCES="$DEVBOX/config/dsh/plugin-sources.yaml"; OUT="/out/skel-dsh"; STRICT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dsh-version) DSH_VER="$2"; shift 2 ;;
    --sources) SOURCES="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --strict) STRICT=1; shift ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done
[ -n "$DSH_VER" ] || { echo "--dsh-version 必填" >&2; exit 2; }
[ -f "$SOURCES" ] || { echo "缺少清单: $SOURCES" >&2; exit 2; }

NODE_BIN="$(command -v node || ls /opt/nvm/versions/node/*/bin/node 2>/dev/null | head -1 || true)"
[ -n "$NODE_BIN" ] || { echo "未找到 node" >&2; exit 3; }
NPM="$(dirname "$NODE_BIN")/npm"
export PATH="$(dirname "$NODE_BIN"):$PATH"

# ---- 1) 解析 DSH 依赖的 cordis 版本 -----------------------------------------
CORDIS_RAW="$("$NPM" view "@deepseek-ai/dsh@${DSH_VER}" dependencies.@deepseek-ai/cordis --json 2>/dev/null || true)"
CORDIS_VER="$(printf '%s' "$CORDIS_RAW" | python3 -c "
import sys,json,re
try:
    v=sys.stdin.read().strip().strip('\"')
    m=re.search(r'[0-9]+\.[0-9]+\.[0-9]+[^ \"]*', v)
    print(m.group(0) if m else '0.0.0')
except: print('0.0.0')
")"
echo "[gen-dsh] DSH=${DSH_VER} cordis=${CORDIS_VER}"
[ "$CORDIS_VER" != "0.0.0" ] || echo "[gen-dsh] 警告：未能解析 cordis 版本，peer 判定将退化为白名单/无 peer 分支"

# ---- 2) 逐插件解析版本 -------------------------------------------------------
# 用 python 解析极简 YAML（避免依赖 pyyaml），输出 TSV: name\turl\trange\tcore
MAP_TSV="$(python3 - "$SOURCES" <<'PY'
import sys
lines=open(sys.argv[1],encoding='utf-8').read().splitlines()
in_plugins=False; cur=None; items=[]
for ln in lines:
    if ln.strip().startswith('#') or not ln.strip(): continue
    if ln.startswith('plugins:'): in_plugins=True; continue
    if not in_plugins: continue
    if ln.startswith('  - '):
        if cur: items.append(cur)
        cur={'name':'','url':'','range':'','core':''}
        rest=ln[4:].strip()
        if rest.startswith('name:'): cur['name']=rest.split(':',1)[1].strip().strip('"\'')
        continue
    if cur and ln.startswith('    '):
        k,_,v=ln.strip().partition(':')
        v=v.strip().strip('"\'')
        if k in ('name','url','range','core'): cur[k]=v
if cur: items.append(cur)
for it in items:
    if it['name']: print('\t'.join([it['name'],it['url'],it['range'],it['core']]))
PY
)"
[ -n "$MAP_TSV" ] || { echo "清单无有效插件" >&2; exit 4; }

mkdir -p "$OUT"
REPORT="$OUT/plugin-versions.tsv"
: > "$REPORT"
DEPS="$OUT/.deps.tmp"; BUNDLES="$OUT/.bundles.tmp"; : > "$DEPS"; : > "$BUNDLES"
FAILED=0

while IFS=$'\t' read -r name url range core; do
  [ -n "$name" ] || continue
  core="${core:-@deepseek-ai/cordis}"
  if [ -n "$url" ]; then
    ver="$url"; why="URL 原样"
  elif [ -n "$range" ]; then
    ver="$range"; why="range 约束"
  else
    out="$(timeout 120 "$HERE/plugin-version-match.sh" "$name" --dsh "$DSH_VER" --cordis "$CORDIS_VER" --core "$core" 2>&1 || true)"
    ver="$(printf '%s' "$out" | sed -n 's/^推荐版本: *//p' | head -1)"
    why="$(printf '%s' "$out" | sed -n 's/^原因: *//p' | head -1)"
    if [ -z "$ver" ] || [ "$ver" = "(无)" ]; then
      # 回退：取 npm 最新稳定版（peer 查询失败 / 非 cordis 白名单 peer 的边界情况）
      latest="$(timeout 40 "$NPM" view "$name" version 2>/dev/null | tail -1 | tr -d '\"' || true)"
      if [ -n "$latest" ]; then
        echo "[gen-dsh]   ⚠ $name peer 判定无果 → 回退最新版 $latest（$why）"
        ver="$latest"; why="fallback-latest: ${why:-peer 无 cordis 约束}"
      else
        echo "[gen-dsh]   ✗ $name 无兼容版本且无法取最新版（$why）"
        printf '%s\t%s\t%s\n' "$name" "NONE" "$why" >> "$REPORT"
        FAILED=$((FAILED+1)); continue
      fi
    fi
  fi
  echo "[gen-dsh]   ✓ $name @ $ver （$why）"
  printf '%s\t%s\t%s\n' "$name" "$ver" "$why" >> "$REPORT"
  python3 -c "import json,sys;print('    '+json.dumps(sys.argv[1])+': '+json.dumps(sys.argv[2])+',')" "$name" "$ver" >> "$DEPS"
  printf '        %s,\n' "$(python3 -c 'import json,sys;print(json.dumps(sys.argv[1]))' "$name")" >> "$BUNDLES"
done <<< "$MAP_TSV"

# ---- 3) 生成 package.json ----------------------------------------------------
# M34 修复：DSH 内置核心 bundle（随 DSH CLI 分发，无需 npm 安装、不在 dependencies 中），
# 必须置于 bundles 数组——它们提供 webServer/tools/llm/sessions/agents 等基础服务。
# 缺失会导致所有第三方插件 pending（waiting for webServer/tools…）、3081 永不监听、/dsh 502。
# 来源：旧稳定镜像 /etc/skel/.dsh/profiles/desktop/package.json 的 bundles 前缀。
CORE_BUNDLES='@deepseek-ai/dsh-base,@deepseek-ai/dsh-web-app,@deepseek-ai/dsh-experimental-plugin-market-bundle,@deepseek-ai/dsh-experimental-auto-review,@deepseek-ai/dsh-personalized-recommendations,@deepseek-ai/dsh-experimental-terminal-bundle,@deepseek-ai/dsh-experimental-forge-bundle'
python3 - "$OUT/package.json" "$DEPS" "$BUNDLES" "$DSH_VER" "$CORE_BUNDLES" <<'PY'
import sys,json
out,deps_f,bundles_f,dsh,cores=sys.argv[1:6]
deps=open(deps_f,encoding='utf-8').read().rstrip().rstrip(',')
third_party=open(bundles_f,encoding='utf-8').read().rstrip().rstrip(',')
core_lines='\n'.join('        '+json.dumps(c)+',' for c in cores.split(',') if c)
# 核心 bundle 在前，第三方插件在后（与旧稳定镜像顺序一致）
bundles=(core_lines+'\n'+third_party).rstrip().rstrip(',')
doc='''{
  "name": "dsh-profile-desktop",
  "private": true,
  "version": "1.0.0",
  "_generated": "由 tools/gen-dsh-plugin-list.sh 从 plugin-sources.yaml 生成（DSH %s）；请勿手工编辑",
  "dependencies": {
%s
  },
  "dsh": {
    "profile": {
      "bundles": [
%s
      ]
    }
  }
}
''' % (dsh, deps, bundles)
# 校验 JSON 合法
json.loads(doc)
open(out,'w',encoding='utf-8').write(doc)
PY
rm -f "$DEPS" "$BUNDLES"
echo "[gen-dsh] 已生成 $OUT/package.json（版本矩阵见 $REPORT）"

if [ "$FAILED" -gt 0 ] && [ "$STRICT" = "1" ]; then
  echo "[gen-dsh] strict 模式：有 $FAILED 个插件无兼容版本，中止" >&2
  exit 5
fi
exit 0
