#!/usr/bin/env bash
# =============================================================================
# gc-tags.sh —— GHCR 包版本滚动回收（v0.4 §4.2 tag GC；IMG-LAYER-002 统一实现）
# 用法: GH_TOKEN=<user PAT> GC_PKG=magpie-gw KEEP=3 bash gc-tags.sh
#       bash gc-tags.sh --report   # 报表模式：只输出「待清理镜像报表」，不删除
#       可选 GC_PROTECT_REGEX：受保护 tag 正则（命中任一即整版本保留）。
#       默认覆盖全部方案族 rolling 别名（gw/ts/dsh/ssh/base/toolchain/core/kit/
#       magpie/caddy/tailscale）与版本锚点（gw-v<VER>）。
# 权限口径（2026-12-11 实锤）：仓库 GITHUB_TOKEN 只有 docker 推拉权限，
#   不能访问 user 命名空间包的 REST API（列表 403/404）——GC 必须使用
#   user PAT（仓库 secrets.REGISTRY_PAT）。
# 策略（多 tag 共享同一 manifest/版本，故按「版本」回收）：
#   · 保护：命中 GC_PROTECT_REGEX 的版本一律保留
#   · 回收：其余版本按 created_at 降序保留最近 KEEP 个，其余 DELETE
#   · GC 口径（docs/20 §4.1.11 / docs/01 §11，2026-12-14 C-2 拍板）：每 tag
#     通道独立计数滚动保留 3；CI 尾步 GC + weekly patrol 兜底；rolling 别名
#     豁免；删除仅 CI 执行并记过程记录
# --report 报表模式（IMG-05 公共部分 / W0-7，2026-12-15）：
#   · 只读不删除：列版本→逐 tag 通道归类（rolling 别名与保护正则豁免；
#     快照 stable-*、kit-*；版本 dsh-<YYYYMMDD-HHMM> / magpie semver-ts
#     （SV-4）；开发 dev-<分支>；缓存 layer-<family>；latest
#     停发通道残留；其余归「未归类」）→ 每通道按 created_at 降序保留 KEEP
#     （默认 3），输出 markdown「待清理镜像报表」——列：镜像:tag / 所属通道 /
#     最后更新时间 / 到期判定（按每通道保留 3 规则）/ 建议动作；供 weekly
#     patrol 人工确认后另行清理（docs/01 §11.2-2），本模式零 DELETE 调用。
#   · 行序：到期（待清理）在前，其后保留、豁免；末行汇总给出保留/删除/豁免计数。
# 实现：候选筛选用 python3（jq 1.6 对 `(x // [])[]` 存在误求值 bug，2026-12-11
#   实锤：候选数错报 3/21，致 GC 静默漏删——见 issues/v20/E2-阶段A.md）。
# 测试注入：设 GC_VERSIONS_FILE=<json 文件> 时跳过 API 分页、直读该文件（与
#   REST /versions 响应同构的版本对象数组），供 bats 离线用例
#   （tests/gc-report.bats）；生产路径（未设该变量）行为与 v0.4 完全一致。
# 无 delete 权限时告警跳过（PR 场景正常：push 仅在 main 分支执行 GC）。
# =============================================================================
set -euo pipefail

REPORT=0
for _a in "$@"; do
  case "${_a}" in
    --report) REPORT=1 ;;
    -h|--help) grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "[gc][FATAL] 未知参数：${_a}（仅支持 --report；默认删除模式不收参数）" >&2; exit 2 ;;
  esac
done

PKG="${GC_PKG:?need GC_PKG}"
KEEP="${KEEP:-3}"
PROTECT="${GC_PROTECT_REGEX:-^(gw|ts|dsh|ssh|base|toolchain|core|kit|magpie|caddy|tailscale)$|^gw-v[0-9]}"
API="https://api.github.com"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

if [ -n "${GC_VERSIONS_FILE:-}" ]; then
  cp "${GC_VERSIONS_FILE}" "${TMP}/p1.json"
else
  AUTH="Authorization: Bearer ${GH_TOKEN:?need GH_TOKEN}"
  PAGE=1
  while :; do
    if ! curl -sf -H "${AUTH}" "${API}/user/packages/container/${PKG}/versions?per_page=100&page=${PAGE}" -o "${TMP}/p${PAGE}.json"; then
      echo "[gc][WARN] 版本列表不可读（权限不足或包不存在）：${PKG}"
      exit 0
    fi
    N="$(python3 -c "import json,sys; print(len(json.load(open('${TMP}/p${PAGE}.json'))))")"
    [ "${N}" -gt 0 ] || break
    PAGE=$((PAGE + 1))
    [ "${PAGE}" -gt 5 ] && break
  done
fi

if [ "${REPORT}" -eq 1 ]; then
  python3 - "${TMP}" "${PROTECT}" "${KEEP}" "${PKG}" << 'PYEOF'
import glob, json, os, re, sys

tmp, prot, keep, pkg = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
pat = re.compile(prot)
versions = []
for f in sorted(glob.glob(os.path.join(tmp, "p*.json"))):
    versions += json.load(open(f))

def tags(v):
    try:
        return v["metadata"]["container"].get("tags") or []
    except (KeyError, TypeError, AttributeError):
        return []

# 通道归类（docs/01 §6/§11.1 口径；rolling 别名与保护正则豁免；
# latest 已拍板停发（docs/10.3 §4），残留列入待清理）
ROLLING = {"stable", "kit", "gw", "ts", "dsh", "ssh", "base",
           "toolchain", "core", "magpie", "caddy", "tailscale"}
R_EXPIRE, R_KEEP, R_EXEMPT = 0, 1, 2

def classify(t):
    """返回 (所属通道, 通道分组key, rank, 到期判定, 建议动作)。"""
    if pat.match(t):
        return ("豁免（保护正则）", "__exempt__", R_EXEMPT, "豁免（保护正则命中）", "豁免，不清理")
    if t in ROLLING:
        return ("豁免（rolling 别名）", "__exempt__", R_EXEMPT, "豁免（rolling 别名）", "豁免，不清理")
    if t == "latest":
        return ("latest（停发通道）", "__latest__", R_EXPIRE,
                "到期（停发通道 latest 残留，docs/10.3 §4）", "人工确认后另行清理")
    if t.startswith("stable-"):
        return ("快照（stable-*）", "snap:stable", None, None, None)
    if t.startswith("kit-"):
        return ("快照（kit-*）", "snap:kit", None, None, None)
    if re.match(r"^dsh-\d{8}-\d{4}$", t):
        return ("版本快照（dsh-<版本>）", "ver:dsh", None, None, None)
    if re.match(r"^v?[0-9]+\.[0-9]+\.[0-9]+-", t):
        return ("版本快照（magpie-<版本>）", "ver:magpie", None, None, None)
    if t.startswith("dev-"):
        return ("开发（%s）" % t, "dev:%s" % t, None, None, None)
    if t.startswith("layer-"):
        fam = re.sub(r"-[0-9a-f]{12}$", "", t)
        return ("缓存 family（%s）" % fam, "layer:%s" % fam, None, None, None)
    if t.isdigit():
        return ("未归类（run_number 数字 tag）", "other:num", None, None, None)
    return ("未归类（%s-*）" % t.split("-")[0], "other:%s" % t.split("-")[0], None, None, None)

rows = []          # (rank, 所属通道, tag, created_at, updated_at, 到期判定, 建议动作)
groups = {}        # 通道分组 key -> {"label":…, "items":[(created_at, tag), …]}
for v in versions:
    ca = v.get("created_at", "")
    ua = v.get("updated_at") or ca
    for t in tags(v):
        label, key, rank, verdict, action = classify(t)
        if rank is not None:      # 豁免 / latest 停发通道，不参与通道计数
            rows.append((rank, label, t, ca, ua, verdict, action))
        else:
            groups.setdefault(key, {"label": label, "items": []})["items"].append((ca, ua, t))
for g in groups.values():
    g["items"].sort(key=lambda x: (x[0], x[2]), reverse=True)   # created_at 降序（同刻回退 tag 序）
    for i, (ca, ua, t) in enumerate(g["items"], 1):
        if i <= keep:
            rows.append((R_KEEP, g["label"], t, ca, ua,
                         "保留（通道内第 %d 新，≤保留 %d）" % (i, keep), "无需动作"))
        else:
            rows.append((R_EXPIRE, g["label"], t, ca, ua,
                         "到期（通道内第 %d 新，超出保留 %d）" % (i, keep), "人工确认后另行清理"))

rows.sort(key=lambda r: r[3], reverse=True)   # 先按最后更新时间降序
rows.sort(key=lambda r: r[0])                 # 稳定排序：到期在前，其后保留、豁免
n_keep = sum(1 for r in rows if r[0] == R_KEEP)
n_del = sum(1 for r in rows if r[0] == R_EXPIRE)
n_exempt = sum(1 for r in rows if r[0] == R_EXEMPT)

print("### 待清理镜像报表（GC_PKG=%s · --report 只读模式，不执行删除）" % pkg)
print()
print("判定规则：docs/01 §11.1 / docs/20 §4.1.11——每 tag 通道独立计数滚动保留 %d；"
      "rolling 别名与保护正则豁免；latest 已拍板停发（docs/10.3 §4），残留列待清理；"
      "删除仅 CI 执行并记过程记录，本报表仅供 weekly patrol 人工确认后另行清理。" % keep)
print()
print("| 镜像:tag | 所属通道 | 最后更新时间 | 到期判定（按每通道保留 3 规则） | 建议动作 |")
print("|---|---|---|---|---|")
for _, label, t, _, ua, verdict, action in rows:
    print("| `%s:%s` | %s | %s | %s | %s |" % (pkg, t, label, ua, verdict, action))
print()
print("[gc-report] %s: 共 %d tag —— 保留 %d，删除 %d，豁免 %d"
      "（--report 仅输出报表不删除；待清理行经人工确认后另行清理，docs/01 §11.2-2）"
      % (pkg, len(rows), n_keep, n_del, n_exempt))
PYEOF
  exit 0
fi

python3 - "${TMP}" "${PROTECT}" "${KEEP}" << 'PYEOF' > "${TMP}/del.txt"
import glob, json, os, re, sys
tmp, prot, keep = sys.argv[1], sys.argv[2], int(sys.argv[3])
pat = re.compile(prot)
versions = []
for f in sorted(glob.glob(os.path.join(tmp, "p*.json"))):
    versions += json.load(open(f))
def tags(v):
    try:
        return v["metadata"]["container"].get("tags") or []
    except (KeyError, TypeError, AttributeError):
        return []
cands = sorted(
    ((v["created_at"], v["id"]) for v in versions if not any(pat.match(t) for t in tags(v))),
    key=lambda x: x[0], reverse=True)
print(f"[gc] {os.environ.get('GC_PKG','')}: 候选 {len(cands)}，保留最近 {keep}", file=sys.stderr)
for _, vid in cands[keep:]:
    print(vid)
PYEOF

TOTAL="$(grep -c . "${TMP}/del.txt" || true)"
if [ "${TOTAL}" -eq 0 ]; then
  echo "[gc] ${PKG}: 无需回收"
  exit 0
fi
AUTH="Authorization: Bearer ${GH_TOKEN:?need GH_TOKEN}"
while read -r ID; do
  [ -n "${ID}" ] || continue
  if curl -sf -X DELETE -H "${AUTH}" "${API}/user/packages/container/${PKG}/versions/${ID}" >/dev/null; then
    echo "[gc] ${PKG}: 已删除 version ${ID}"
  else
    echo "[gc][WARN] ${PKG}: version ${ID} 删除失败（无 delete-packages 权限？）跳过"
  fi
done < "${TMP}/del.txt"
echo "[gc] ${PKG}: 完成（候选 ${TOTAL}，保留最近 ${KEEP}）"
