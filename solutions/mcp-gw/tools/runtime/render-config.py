#!/usr/bin/env python3
"""mcp-gw 渲染器：统一 YAML（唯一数据源，schema_version=3.0）→ 实例配置 / supervisor 编排 / Caddy 路由。

输入：mcp-gw.yaml（meta/config 两层有效；config.services.<name>.instances[].endpoint 内嵌端口路由，
      tests 内嵌在 service / instance 条目——测试跟着服务走，本脚本只读不渲染测试）。
输出（默认 /run/mcp-gw/rendered，建议 tmpfs，凭证不落盘）：
  instances/<service>-<instance>/mcp.config.json   # launcher 契约（MCP_GW_CONFIG 指向）
  supervisor/conf.d/mcp.conf                       # Caddy + N 实例 supergateway 程序段
  caddy/Caddyfile                                  # listen 端口（https=tls internal）+ 路由 + /healthz
"""
import json
import os
import sys

import yaml

LAUNCHERS = {
    "gerrit": "/opt/mcp/gerrit/venv/bin/python /opt/mcp/gerrit/launcher.py",
    "atlassian": "/opt/mcp/atlassian/venv/bin/python /opt/mcp/atlassian/launcher.py",
    "github": "node /opt/mcp/github/launcher.mjs",
    "jenkins": "node /opt/mcp/jenkins/launcher.mjs",
}

TRANSPORTS = {"streamable-http": "streamableHttp", "streamablehttp": "streamableHttp",
              "sse": "sse", "ws": "ws", "stdio": "stdio"}


def service_section(name, spec, inst):
    """inst 为 instances[] 中的一条；返回该实例的 services.<name> 段（launcher 契约）。"""
    def pick(k, default=None):
        v = (inst or {}).get(k, spec.get(k))
        return v if v is not None else default
    if name == "gerrit":
        return {"enabled": True, "baseUrl": pick("base_url"), "instanceName": pick("instance_name", "Gerrit"),
                "username": pick("username"), "httpPassword": pick("http_password"), "instances": []}
    if name == "github":
        return {"enabled": True, "baseUrl": pick("base_url", "https://github.com"), "pat": pick("pat"), "scope": pick("scope", "")}
    if name == "jenkins":
        return {"enabled": True, "baseUrl": pick("base_url"), "username": pick("username"), "apiToken": pick("api_token"),
                "readOnly": bool(pick("read_only", True)), "instances": []}
    if name == "atlassian":
        return {"enabled": True, "deployment": pick("deployment", "cloud"), "jiraBaseUrl": pick("jira_base_url"),
                "confluenceBaseUrl": pick("confluence_base_url"), "email": pick("email"),
                "personalAccessToken": pick("jira_pat", pick("pat")), "confluencePersonalAccessToken": pick("confluence_pat", ""),
                "projectScope": pick("project_scope", []), "spaceScope": pick("space_scope", [])}
    raise SystemExit(f"[render] 未知服务类型: {name}")


def main():
    if len(sys.argv) != 3:
        raise SystemExit("用法: render-config.py <mcp-gw.yaml> <out_dir>")
    yaml_path, out_dir = sys.argv[1], sys.argv[2]
    doc = yaml.safe_load(open(yaml_path, encoding="utf-8"))
    meta = doc.get("meta", {})
    if str(meta.get("schema_version", "")) != "3.0":
        raise SystemExit('[render] meta.schema_version != "3.0"：请先 tools/ops/init-config.sh --from-legacy 迁移')
    cfg = doc.get("config", {})
    services = cfg.get("services") or {}
    if not services:
        raise SystemExit("[render] config.services 为空：至少需要一个服务")
    listen = int(cfg.get("listen", 8888))
    scheme = str(cfg.get("scheme", "https")).lower()
    if scheme not in ("http", "https"):
        raise SystemExit(f"[render] config.scheme 非法: {scheme}（只支持 http/https）")

    inst_dir = os.path.join(out_dir, "instances")
    sup_dir = os.path.join(out_dir, "supervisor", "conf.d")
    caddy_dir = os.path.join(out_dir, "caddy")
    for d in (inst_dir, sup_dir, caddy_dir):
        os.makedirs(d, exist_ok=True)

    programs, routes = [], []
    gw_port = 9000
    count = 0
    for name, spec in sorted(services.items()):
        if name not in LAUNCHERS:
            raise SystemExit(f"[render] 不支持的服务: {name}（支持: {', '.join(sorted(LAUNCHERS))}）")
        instances = spec.get("instances") or []
        if not instances:
            raise SystemExit(f"[render] 服务 {name} 无 instances")
        for inst in instances:
            ep = inst.get("endpoint") or {}
            if not ep.get("port") or not ep.get("route"):
                raise SystemExit(f"[render] {name}/{inst.get('id')} 缺 endpoint.port/route")
            inst_id = str(inst.get("id", "default"))
            gw_port = int(ep["port"])
            transport = TRANSPORTS.get(str(ep.get("transport", "streamable-http")).lower(), "streamableHttp")
            route = str(ep["route"])

            rel = f"{name}-{inst_id}"
            cdir = os.path.join(inst_dir, rel)
            os.makedirs(cdir, exist_ok=True)
            cpath = os.path.join(cdir, "mcp.config.json")
            with open(cpath, "w", encoding="utf-8") as f:
                json.dump({"configVersion": 1, "services": {name: service_section(name, spec, inst)}},
                          f, ensure_ascii=False, indent=2)
            os.chmod(cpath, 0o600)

            program_id = f"mcp-{rel}"
            env = f'MCP_SUITE_CONFIG="{cpath}"'  # launcher 契约（sites/ 沿用旧资产 MCP_SUITE_CONFIG）
            gw_cmd = (f"/usr/local/bin/supergateway --stdio '{LAUNCHERS[name]}' "
                      f"--outputTransport {transport} --port {gw_port} --baseUrl http://127.0.0.1:{gw_port}")
            programs.append(
                f'[program:{program_id}]\n'
                f'command=bash -c "exec {gw_cmd}"\n'
                f'environment={env}\n'
                f'directory=/opt/mcp/{name}\n'
                f'user=mcp\nautostart=true\nautorestart=true\nstartretries=5\n'
                f'stdout_logfile=/var/log/mcp-gw/{program_id}.log\n'
                f'stderr_logfile=/var/log/mcp-gw/{program_id}.err.log\n'
            )
            # supergateway streamableHttp 端点固定挂 /mcp：外部路由剥前缀改写到 /mcp
            routes.append(
                f"  handle {route}/* {{\n    rewrite * /mcp\n    reverse_proxy 127.0.0.1:{gw_port}\n  }}\n"
                f"  handle {route} {{\n    rewrite * /mcp\n    reverse_proxy 127.0.0.1:{gw_port}\n  }}\n")
            count += 1

    caddy_prog = (
        '[program:caddy]\n'
        f'command=/usr/bin/caddy run --config {caddy_dir}/Caddyfile --adapter caddyfile\n'
        'environment=XDG_DATA_HOME="/var/lib/caddy",XDG_CONFIG_HOME="/var/lib/caddy"\n'
        'user=mcp\nautostart=true\nautorestart=true\nstartretries=5\n'
        'stdout_logfile=/var/log/mcp-gw/caddy.log\n'
        'stderr_logfile=/var/log/mcp-gw/caddy.err.log\n'
    )
    with open(os.path.join(sup_dir, "mcp.conf"), "w", encoding="utf-8") as f:
        f.write(caddy_prog + "".join(programs))

    tls_line = "  tls internal\n" if scheme == "https" else ""
    site = f"{scheme}://127.0.0.1:{listen}, {scheme}://localhost:{listen}"  # 裸 ":port" 无证书身份（TLS internal error）；127.0.0.1+localhost 双名签一张内部证书
    # GW-6 真机批次：外部访问口子。容器仅回环可握手（127.0.0.1/localhost 名）——宿主经
    # docker-proxy（源=网桥 IP、无 SNI）命中站点匹配失败即 TLS alert internal error。
    #   MCP_GW_SITE_EXTRA    逗号分隔追加站点名（LAN IP / 对外域名等），并入同一站点组；
    #   MCP_GW_DEFAULT_SNI   无 SNI 客户端（IP 直连/健康探针）的证书身份兜底（全局 default_sni）。
    _extra = (os.environ.get("MCP_GW_SITE_EXTRA", "") or "").strip()
    if _extra:
        _names = ",".join(
            f"{scheme}://{_n.strip()}:{listen}" for _n in _extra.split(",") if _n.strip()
        )
        if _names:
            site = f"{site}, {_names}"
    _default_sni = (os.environ.get("MCP_GW_DEFAULT_SNI", "") or "").strip()
    _global = "{\n  admin off\n"
    if _default_sni:
        _global += f"  default_sni {_default_sni}\n"
    _global += "}\n\n"
    caddy = (
        _global +
        f'{site} {{\n'
        + tls_line
        + "".join(routes)
        + '  handle /healthz {\n    respond "ok" 200\n  }\n'
        + f'  handle {{\n    respond "mcp-gw: unknown route" 404\n  }}\n'
        + "}\n"
    )
    with open(os.path.join(caddy_dir, "Caddyfile"), "w", encoding="utf-8") as f:
        f.write(caddy)
    print(f"[render] instances={count} listen={listen} scheme={scheme} -> {out_dir}")


if __name__ == "__main__":
    main()
