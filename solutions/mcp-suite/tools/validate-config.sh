#!/usr/bin/env bash
# =============================================================================
# validate-config.sh —— mcp-suite 三层配置校验器（v1.0 · 2026-12-12）
# 用法: validate-config.sh <mcp-suite.yaml>
# 校验（任一 FAIL 即 exit 1 并逐条列出；WARN 不阻断）：
#   结构：YAML 可解析；meta.schema_version=="2.0"；meta/config/runtime 三层节存在
#   配置：config.listen 为数字；config.image 空 = 默认别名（不报错）
#   服务：endpoints 引用的 (service,instance) 必须存在于 config.services；port 数字；
#         transport 枚举；base_url 等必须 https://
#   凭证：instances 凭证字段非空、非占位（<...>/placeholder/changeme/example.com/example.invalid）
#   运行时：runtime 节存在即可（内容为自动生成，不校验）
# =============================================================================
set -uo pipefail
[ -n "${1:-}" ] && [ -f "$1" ] || { echo "用法: validate-config.sh <mcp-suite.yaml>" >&2; exit 1; }
F="$1"
python3 - "$F" <<'PYEOF'
import re, sys
try:
    import yaml
except ImportError:
    print("FAIL: python3 缺 yaml 模块，无法校验"); sys.exit(1)
doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
if not isinstance(doc, dict):
    print("FAIL: YAML 顶层不是映射"); sys.exit(1)
fails, warns = [], []

meta = doc.get("meta") or {}
cfg = doc.get("config") or {}
rt = doc.get("runtime")
if str(meta.get("schema_version", "")) != "2.0":
    fails.append('meta.schema_version != "2.0"（现=%r）；旧格式请 tools/init-config.sh --migrate' % meta.get("schema_version"))
if not str(meta.get("host", "")).strip():
    fails.append("meta.host 缺失")
if not cfg or not isinstance(cfg, dict):
    fails.append("缺少 config 层（三层 schema：meta/config/runtime）")
if rt is None:
    fails.append("缺少 runtime 层（自动生成层骨架也必须存在）")

if isinstance(cfg, dict) and cfg:
    listen = cfg.get("listen")
    if not (isinstance(listen, int) and 1 <= listen <= 65535):
        fails.append("config.listen 非法（须 1-65535 数字，现=%r）" % (listen,))
    img = str(cfg.get("image", "") or "").strip()
    if img and not re.match(r"^\S+(:\S+)?(@sha256:[0-9a-f]{64})?$", img):
        warns.append("config.image 形态异常（%s）" % img)

    services = cfg.get("services") or {}
    PLACEHOLDER = ("<", "placeholder", "changeme", "example.com", "example.invalid")
    def bad_cred(v):
        s = str(v or "").strip()
        return (not s) or any(p in s.lower() for p in PLACEHOLDER)
    CRED_FIELDS = ("http_password", "pat", "api_token", "email")
    inst_ids = {}
    for name, spec in services.items():
        if not isinstance(spec, dict):
            fails.append("services.%s 不是映射" % name); continue
        insts = spec.get("instances") or [spec]
        ids = []
        for inst in insts:
            iid = str(inst.get("id", "default"))
            ids.append(iid)
            for f in ("base_url", "jira_base_url", "confluence_base_url"):
                v = str(inst.get(f, "") or "")
                if v and not v.startswith("https://"):
                    fails.append("services.%s.%s.%s 须 https:// 开头（现=%s）" % (name, iid, f, v))
            for f in CRED_FIELDS:
                if f in inst and bad_cred(inst.get(f)):
                    fails.append("services.%s.%s.%s 为空或占位值" % (name, iid, f))
        inst_ids[name] = ids

    endpoints = cfg.get("endpoints") or []
    if not endpoints:
        fails.append("config.endpoints 为空：至少需要一条端点")
    TRANSPORTS = {"streamable-http", "streamablehttp", "sse", "ws", "stdio"}
    seen = set()
    for ep in endpoints:
        n = str(ep.get("service", "")); iid = str(ep.get("instance", "default"))
        if (n, iid) in seen:
            warns.append("endpoints 重复条目 %s/%s" % (n, iid))
        seen.add((n, iid))
        if n not in services:
            fails.append("endpoints 引用未定义服务 %s" % n); continue
        if iid not in inst_ids.get(n, []):
            fails.append("endpoints 引用不存在的实例 %s/%s（可用=%s）" % (n, iid, inst_ids.get(n)))
        port = ep.get("port")
        if port is not None and not (isinstance(port, int) and 1 <= port <= 65535):
            fails.append("endpoints %s/%s port 非法（%r）" % (n, iid, port))
        tr = str(ep.get("transport", "streamable-http")).lower()
        if tr not in TRANSPORTS:
            fails.append("endpoints %s/%s transport 非法（%s）" % (n, iid, tr))

for f in fails: print("FAIL:", f)
for w in warns: print("WARN:", w)
if not fails and not warns:
    print("validate: PASS（三层结构与服务/端点/凭证校验全部通过）")
sys.exit(1 if fails else 0)
PYEOF
