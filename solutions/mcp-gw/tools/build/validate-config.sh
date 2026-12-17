#!/usr/bin/env bash
# =============================================================================
# validate-config.sh —— mcp-gw 统一配置校验（schema 3.0，tests 内嵌 service/instance）
# 用法: validate-config.sh <mcp-gw.yaml>；exit 0=通过
# 检查：schema 门禁 / listen+scheme / backup 三参 / services 白名单与 instances /
#       endpoint port+route+transport（route 全局唯一）/ tests 结构（type/path/expect）/
#       占位符指纹（值以 < 开头 = FAIL，骨架属预期，补全真实值后重跑）
# =============================================================================
set -uo pipefail
YAML="${1:-}"
[ -n "$YAML" ] && [ -f "$YAML" ] || { echo "[validate] 用法: validate-config.sh <mcp-gw.yaml>" >&2; exit 2; }
python3 - "$YAML" <<'PY'
import sys

import yaml

doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
errs, warns = [], []
SUPPORTED = {"gerrit", "atlassian", "github", "jenkins"}
TRANSPORTS = {"streamable-http", "sse", "ws", "stdio"}

meta = doc.get("meta") or {}
if str(meta.get("schema_version", "")) != "3.0":
    errs.append(f'meta.schema_version != "3.0"（现 {meta.get("schema_version")!r}）；请先 init-config 迁移')
cfg = doc.get("config") or {}
listen = cfg.get("listen")
if not isinstance(listen, int) or not (1 <= listen <= 65535):
    errs.append(f"config.listen 非法: {listen!r}")
scheme = str(cfg.get("scheme", "https")).lower()
if scheme not in ("http", "https"):
    errs.append(f"config.scheme 非法: {scheme!r}（http/https）")
bk = cfg.get("backup") or {}
for k in ("repo", "dir", "prefix"):
    if not str(bk.get(k, "")).strip():
        errs.append(f"config.backup.{k} 为空")


def placeholder(v):
    return isinstance(v, str) and v.strip().startswith("<")


def check_tests(owner, tests):
    for i, t in enumerate(tests or []):
        tag = f"{owner}.tests[{i}]"
        if not isinstance(t, dict):
            errs.append(f"{tag} 非对象"); continue
        ttype = str(t.get("type", "http")).lower()
        if ttype not in ("http", "mcp"):
            errs.append(f"{tag}.type 非法: {ttype}（http/mcp）")
        if ttype == "http" and not str(t.get("path", "")).startswith("/"):
            errs.append(f"{tag}.path 必须以 / 开头")
        if ttype == "http" and not isinstance(t.get("expect_status", 200), int):
            errs.append(f"{tag}.expect_status 必须是整数")
        if ttype == "mcp" and str(t.get("op", "tools_list")) not in ("initialize", "tools_list", "tools_call"):
            errs.append(f"{tag}.op 非法（initialize/tools_list/tools_call）")
        if ttype == "mcp" and str(t.get("op", "")) == "tools_call" and not t.get("tool"):
            errs.append(f"{tag}.tools_call 缺 tool 名")
        for k, v in t.items():
            if placeholder(v):
                errs.append(f"{tag}.{k} 是占位符")


services = cfg.get("services") or {}
if not services:
    errs.append("config.services 为空")
routes_seen = {}
seen_ports = {}
for name, spec in sorted(services.items()):
    if name not in SUPPORTED:
        errs.append(f"services.{name} 不在支持清单: {sorted(SUPPORTED)}")
        continue
    insts = spec.get("instances") or []
    if not insts:
        errs.append(f"services.{name}.instances 为空")
    check_tests(f"services.{name}", spec.get("tests"))
    for inst in insts:
        iid = str(inst.get("id", "main"))
        tag = f"services.{name}.{iid}"
        ep = inst.get("endpoint") or {}
        port = ep.get("port")
        if not isinstance(port, int) or not (1 <= port <= 65535):
            errs.append(f"{tag}.endpoint.port 非法: {port!r}")
        route = str(ep.get("route", ""))
        if not route.startswith("/"):
            errs.append(f"{tag}.endpoint.route 必须以 / 开头: {route!r}")
        elif route in routes_seen:
            errs.append(f"{tag}.endpoint.route 与 {routes_seen[route]} 重复: {route}")
        else:
            routes_seen[route] = tag
        if str(ep.get("transport", "streamable-http")).lower() not in TRANSPORTS:
            errs.append(f"{tag}.endpoint.transport 非法: {ep.get('transport')!r}")
        if port in seen_ports:
            errs.append(f"{tag}.endpoint.port 冲突: {port}（与 {seen_ports[port]} 重复）")
        else:
            seen_ports[port] = tag
        if not isinstance(inst.get("tests"), list):
            errs.append(f"{tag}.tests 缺失（列表，可为空——测试跟着实例走）")
        check_tests(tag, inst.get("tests"))
        cred_fields = {"gerrit": ("base_url", "username", "http_password"),
                       "atlassian": ("jira_base_url", "email", "jira_pat", "confluence_pat"),
                       "github": ("base_url", "pat"),
                       "jenkins": ("base_url", "username", "api_token")}.get(name, ())
        for f in cred_fields:
            if placeholder(inst.get(f)):
                errs.append(f"{tag}.{f} 是占位符（{inst.get(f)!r}）")
            elif not str(inst.get(f, "")).strip():
                errs.append(f"{tag}.{f} 为空")

print(f"[validate] listen={listen} scheme={scheme} services={len(services)} routes={len(routes_seen)}")
for w in warns:
    print(f"[warn] {w}")
if errs:
    for e in errs:
        print(f"[FAIL] {e}")
    print(f"[validate] 结果：FAIL（{len(errs)} 项）")
    sys.exit(1)
print("[validate] 结果：PASS")
PY
