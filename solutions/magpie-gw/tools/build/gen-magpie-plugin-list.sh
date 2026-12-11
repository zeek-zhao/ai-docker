#!/usr/bin/env bash
# [共享文件] 与另一方案目录（devbox/magpie-gw）同名文件 hash 必须一致（CI sync-check 校验）；修改时双向同步。
# =============================================================================
# gen-magpie-plugin-list.sh —— 从 plugin-sources.yaml 动态生成 Magpie 插件清单
# 文档编号：WP-004 §1.2 配套工具 · 维护人：zeek.zhao（AI 维护） · 2026-12-03
#
# 职责（构建期执行，对标 gen-dsh-plugin-list.sh）：
#   1) 读 config/magpie/plugin-sources.yaml（包名/链接/可选 range/off/options）
#   2) 每个 npm 包调 plugin-version-match.sh <name> --magpie <版本> → 兼容最新版；
#      无果回退 npm latest，再无果回退现有清单版本（保证无网络时幂等）
#   3) 生成 plugins-package.json（dependencies 固定版本，供 bun install）
#      和 plugins.json（spec 带版本，保留 url 型/off/options 内置项）
#      两者均为生成物（v10 D7/V3）：不入库，构建期输出到 --out 工作目录
#
# 用法：
#   gen-magpie-plugin-list.sh --magpie-version <版本> [--sources <yaml>] [--out <dir>] [--strict]
#     --magpie-version  必填，Magpie 版本（如 0.1.5473）
#     --sources         默认 config/magpie/plugin-sources.yaml
#     --out             默认 config/magpie（原地生成；构建期指向 /out/magpie-gen，生成物不入库）
#     --strict          任一插件解析失败即中止（默认回退并告警）
#
# 内置项保护（DSH M34 教训）：url 型 / off 型 / 带 options 的项原样保留属性，
# 不得因"peer 判定无果"丢弃；生成器输出前后做条目数校验。
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DEVBOX="$(cd "$HERE/../.." && pwd)"  # v10 归位 tools/build/ 后：solutions/devbox 根

MP_VER=""; SOURCES="$DEVBOX/config/magpie/plugin-sources.yaml"; OUT="$DEVBOX/config/magpie"; STRICT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --magpie-version) MP_VER="$2"; shift 2 ;;
    --sources) SOURCES="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --strict) STRICT=1; shift ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done
[ -n "$MP_VER" ] || { echo "--magpie-version 必填" >&2; exit 2; }
[ -f "$SOURCES" ] || { echo "缺少清单: $SOURCES" >&2; exit 2; }

NODE_BIN="$(command -v node || ls /opt/nvm/versions/node/*/bin/node 2>/dev/null | head -1 || true)"
[ -n "$NODE_BIN" ] || { echo "未找到 node" >&2; exit 3; }
NPM="$(dirname "$NODE_BIN")/npm"
export PATH="$(dirname "$NODE_BIN"):$PATH"

# 现有清单版本快照（回退用，保证无网络幂等）
OLD_PKG="${MAGPIE_OLD_PKG:-$OUT/plugins-package.json}"  # 回退源：同目录既有生成物（无则跳过，无网络幂等）
mkdir -p "$OUT"

# ---- 1) 解析 YAML → JSON（python 极简解析，支持 name/url/range/off/options）----
ITEMS_JSON="$(python3 - "$SOURCES" <<'PY'
import sys, json, re
lines=open(sys.argv[1],encoding='utf-8').read().splitlines()
in_plugins=False; cur=None; items=[]
def flush():
    global cur
    if cur and cur.get('name'):
        items.append(cur)
    cur=None
for ln in lines:
    stripped=ln.strip()
    if stripped.startswith('#') or not stripped: continue
    if ln.startswith('plugins:'): in_plugins=True; continue
    if not in_plugins: continue
    if ln.startswith('  - '):
        flush(); cur={'name':'','url':'','range':'','off':False,'options':{}}
        rest=ln[4:].strip()
        if rest.startswith('name:'):
            cur['name']=rest.split(':',1)[1].strip().strip('"\'')
        continue
    if cur and ln.startswith('    '):
        key,_,val=ln.strip().partition(':')
        val=val.strip()
        if key=='options':
            cur['_in_options']=True
            continue
        if cur.get('_in_options') and ln.startswith('      '):
            k2,_,v2=ln.strip().partition(':')
            v2=v2.strip().strip('"\'')
            cur['options'][k2]=v2
            continue
        cur['_in_options']=False
        val=val.strip('"\'')
        if key=='name': cur['name']=val
        elif key=='url': cur['url']=val
        elif key=='range': cur['range']=val
        elif key=='off': cur['off']=(val.lower()=='true')
flush()
for it in items: it.pop('_in_options',None)
print(json.dumps(items,ensure_ascii=False))
PY
)"
ITEM_COUNT="$(printf '%s' "$ITEMS_JSON" | python3 -c 'import sys,json;print(len(json.load(sys.stdin)))')"
[ "$ITEM_COUNT" -gt 0 ] || { echo "清单无有效插件" >&2; exit 4; }
echo "[gen-magpie] Magpie=${MP_VER} 插件项=${ITEM_COUNT}"

# ---- 2) 逐项解析版本 ---------------------------------------------------------
python3 - "$ITEMS_JSON" "$MP_VER" "$OLD_PKG" "$HERE/plugin-version-match.sh" "$NPM" "$STRICT" "$OUT" <<'PY'
import sys, json, subprocess, os, time
items=json.loads(sys.argv[1]); mp=sys.argv[2]; old_pkg=sys.argv[3]; matcher=sys.argv[4]; npm=sys.argv[5]; strict=sys.argv[6]=='1'; OUT=sys.argv[7]
old_deps={}
try: old_deps=json.load(open(old_pkg,encoding='utf-8')).get('dependencies',{})
except Exception: pass

# v11 C2/F4：github: 源支持 GH_PROXY_PREFIX 代理前缀；GitHub 不可达且无前缀时跳过该插件并告警
#   （单点失败源不拖垮整批生成）。前缀约定：https://ghproxy.example/ + https://github.com/...（ghproxy 惯例）
GH_PREFIX=os.environ.get('GH_PROXY_PREFIX','')
def gh_reachable():
    # v14 RF（refactor-10）：CI runner 上 github.com 探测曾出现瞬时 DNS 失败 → strict 中止整批。
    # 加固：github.com 重试 3 次（6s 超时、2s 间隔）→ codeload.github.com 兜底 → GH_PROXY_PREFIX。
    probes = ['https://github.com', 'https://codeload.github.com']
    if GH_PREFIX:
        probes.append(GH_PREFIX + 'https://github.com')
    for attempt in range(3):
        for probe in probes:
            try:
                if subprocess.run(['curl', '-fsS', '-m', '6', '-o', '/dev/null', probe],
                                  timeout=10).returncode == 0:
                    return True
            except Exception:
                pass
        if attempt < 2:
            time.sleep(2)
    return False

def resolve(it):
    name=it['name']
    if it.get('url'):
        return it['url'], 'URL 原样'
    if it.get('range'):
        return it['range'], 'range 约束'
    # 1) 版本匹配器（--magpie 独立模式）
    try:
        out=subprocess.run([matcher,name,'--magpie',mp],capture_output=True,text=True,timeout=120).stdout
        for ln in out.splitlines():
            if ln.startswith('推荐版本:') and '(无)' not in ln:
                v=ln.split(':',1)[1].strip()
                if v: return v,'magpie 兼容匹配'
    except Exception: pass
    # 2) npm latest
    try:
        v=subprocess.run([npm,'view',name,'version'],capture_output=True,text=True,timeout=40).stdout.strip().splitlines()[-1].strip('"')
        if v and v not in ('null','(empty)'): return v,'fallback-latest'
    except Exception: pass
    # 3) 现有清单版本（无网络幂等）
    if name in old_deps:
        return old_deps[name],'fallback-existing'
    return None,'无法解析'

deps={}; plugins=[]; failed=0
GH_OK=None  # 惰性探测：首个 github: 源出现时才探测一次
for it in items:
    name=it['name']; ver,why=resolve(it)
    if not ver:
        print(f'[gen-magpie]   ✗ {name} {why}'); failed+=1; continue
    if it.get('url') and str(ver).startswith('github:'):
        if GH_OK is None: GH_OK=gh_reachable()
        if not GH_OK and not GH_PREFIX:
            print(f'[gen-magpie]   ⚠ 跳过 {name}（github 不可达且未配置 GH_PROXY_PREFIX，单点失败源不拖垮整批；可用 GH_PROXY_PREFIX 或显式版本恢复）',file=sys.stderr)
            failed+=1; continue
        deps[name]=ver
        # v12-2：github: 依赖固化为「前缀 + tarball URL」写进清单——运行期面板更新直接拉
        # tarball，不依赖 git 解析；无 tag 时用 HEAD。运行期不可原地改源（见 maintenance.md）。
        _repo=str(ver)[len('github:'):].split('@')[0].strip('/')
        _ref=str(ver)[len('github:'):].split('@',1)[1] if '@' in str(ver)[len('github:'):] else 'HEAD'
        spec=GH_PREFIX+f'https://codeload.github.com/{_repo}/tar.gz/{_ref}'
        print(f'[gen-magpie]   ✓ {name} @ {_ref}（tarball 固化{"，经前缀 "+GH_PREFIX if GH_PREFIX else "，直连"}）')
        entry={'spec':spec}
        if it.get('off'): entry['off']=True
        if it.get('options'): entry['options']=it['options']
        plugins.append(entry)
        continue
    print(f'[gen-magpie]   ✓ {name} @ {ver} ({why})')
    if it.get('url'):
        deps[name]=ver
        spec=ver  # url 型 spec 原样（github:...）
    else:
        deps[name]=ver
        spec=f'{name}@{ver}'
    entry={'spec':spec}
    if it.get('off'): entry['off']=True
    if it.get('options'): entry['options']=it['options']
    plugins.append(entry)

# 内置项数量校验：生成的 plugins 条目数应等于输入项数（失败项除外）
if len(plugins)!=len(items)-failed:
    print(f'[gen-magpie] 警告：条目数不符 生成={len(plugins)} 期望={len(items)-failed}',file=sys.stderr)

pkg={'name':'magpie-plugins','private':True,
     '_generated':f'由 tools/gen-magpie-plugin-list.sh 从 plugin-sources.yaml 生成（Magpie {mp}）；请勿手工编辑',
     'dependencies':deps}
plug={'plugins':plugins}
json.dump(pkg,open(OUT+'/plugins-package.json','w',encoding='utf-8'),indent=2,ensure_ascii=False)
json.dump(plug,open(OUT+'/plugins.json','w',encoding='utf-8'),indent=2,ensure_ascii=False)
print(f'[gen-magpie] 已生成 plugins-package.json（{len(deps)} deps）+ plugins.json（{len(plugins)} plugins）')
if failed and strict:
    print(f'[gen-magpie] strict 模式：{failed} 项解析失败，中止',file=sys.stderr)
    sys.exit(5)
PY

echo "[gen-magpie] 完成。输出目录: $OUT"
