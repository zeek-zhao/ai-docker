#!/usr/bin/env bash
# =============================================================================
# svc.d/mcpgw.sh —— mcp-gw 插件（svc 服务名 mcpgw）：网关差异实现（v24 SV-3 · 决议 D）
# 差异点：
#   1) help 正文：服务类型×实例展开（部署目录 config.yaml services.<类型>.instances[]）；
#   2) test 差异：mcp 语义探针为真——对每实例 route 发 MCP initialize JSON-RPC，
#      判 HTTP 200 + 协议头（content-type application/json / MCP 会话头）；
#   3) status：默认 compose ps/健康 + config.yaml 在位校验。
# 数据源：部署目录 config.yaml（gen-config.py 产物，容器只读挂载 /run/config/mcp-gw.yaml）。
# =============================================================================
svc_help_text() { # svc help mcpgw：类型×实例展开
    [ -f "$SVC_DIR/config.yaml" ] || { echo "  插件正文（mcpgw）: 部署目录 config.yaml 缺失——先重跑 install.sh（gen-config.py）"; return 0; }
    python3 - "$SVC_DIR/config.yaml" <<'PY'
import sys
try:
    import yaml
except ImportError:
    print("  插件正文（mcpgw）: python3/yaml 不可用，无法展开实例")
    sys.exit(0)
doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
cfg = doc.get("config") or {}
svcs = cfg.get("services") or {}
print("  插件正文（mcpgw）: MCP 网关（Caddy 唯一入口 :%s，自签 https；类型×实例路由表如下）"
      % cfg.get("listen", 8888))
total = 0
for stype, s in sorted(svcs.items()):
    if not isinstance(s, dict):
        continue
    for inst in s.get("instances") or []:
        if not isinstance(inst, dict):
            continue
        total += 1
        ep = inst.get("endpoint") or {}
        print("    %-10s %-8s :%-5s %-22s %s"
              % (stype, inst.get("id", "-"), ep.get("port", "-"),
                 ep.get("route", "-"), ep.get("transport", "-")))
if not total:
    print("    （config.yaml 无实例——问卷 mcp 类型/实例数未选中？）")
print("  语义探针：svc test mcpgw 对每实例 POST {scheme}://127.0.0.1:<宿主监听><route>")
print("    initialize JSON-RPC，判 HTTP 200 + content-type:application/json（协议头）")
print("  上游凭证：实例自带 base_url/pat 等（config.yaml 0600，勿外传）。")
PY
}

_svc_gw_listen() { # 宿主侧网关监听端口（.env DEPLOY_LISTEN_PORT，缺省 8888）
    local p=""
    [ -f "$SVC_DIR/.env" ] && p="$(grep -E '^DEPLOY_LISTEN_PORT=' "$SVC_DIR/.env" | head -1 | cut -d= -f2)"
    printf '%s' "${p:-8888}"
}

_svc_mcp_probe() { # 单实例语义探针：<scheme>://127.0.0.1:<listen><route> → 200+协议头
    # $1=route；initialize JSON-RPC（streamable-http 语义）；探针从宿主经 Caddy 入口
    local route="$1" listen hdr body
    listen="$(_svc_gw_listen)"
    hdr="$(curl -sk -D - -o /dev/null --max-time 8 \
        -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
        -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"svc-probe","version":"1.0"}}}' \
        "https://127.0.0.1:${listen}${route}" 2>/dev/null || true)"
    case "$(printf '%s' "$hdr" | head -1 | awk '{print $2}')" in
        200) ;;
        *)   printf '%s' "$hdr" | head -1 | awk '{print "码:"$2}'; return 1 ;;
    esac
    # 协议头判定：content-type 含 application/json 或 text/event-stream（MCP 传输头）
    if printf '%s' "$hdr" | grep -qiE '^content-type:.*(application/json|text/event-stream)'; then
        return 0
    fi
    printf '非MCP协议头'; return 1
}

svc_status() { # 差异：默认 + config.yaml 在位校验
    svc_default_status "$1" || return 1
    if [ -f "$SVC_DIR/config.yaml" ]; then
        slog_info "config.yaml 在位（$SVC_DIR/config.yaml，容器只读挂载 /run/config/mcp-gw.yaml）"
    else
        slog_warn "config.yaml 缺失（gen-config.py 未跑？重跑 install.sh）"
        return 1
    fi
    return 0
}

svc_test() { # 默认 selftest + 每实例 MCP 语义探针（真实现）
    local rc=0
    svc_default_test "$1" || rc=$?
    [ -f "$SVC_DIR/config.yaml" ] || { slog_warn "语义探针跳过（config.yaml 缺失）"; return "$rc"; }
    local routes
    routes="$(python3 - "$SVC_DIR/config.yaml" <<'PY'
import sys, yaml
try:
    doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
except Exception:
    sys.exit(0)
for s in (doc.get("config") or {}).get("services", {}).values():
    if not isinstance(s, dict):
        continue
    for i in s.get("instances") or []:
        if isinstance(i, dict):
            r = (i.get("endpoint") or {}).get("route")
            if r:
                print(r)
PY
)"
    [ -n "$routes" ] && slog_info "MCP 语义探针：对 $(printf '%s\n' "$routes" | wc -l) 个实例 route 发 initialize JSON-RPC"
    local r bad=0 msg
    while IFS= read -r r; do
        [ -n "$r" ] || continue
        if msg="$(_svc_mcp_probe "$r")"; then
            slog_info "实例探针 $r → 200 + MCP 协议头"
        else
            slog_warn "实例探针 $r → 失败（${msg:-无响应}）"
            bad=$((bad + 1))
        fi
    done <<EOF2
$(printf '%s\n' "$routes")
EOF2
    [ "$bad" -eq 0 ] || rc=1
    return "$rc"
}
