#!/usr/bin/env python3
"""mcp-suite 渲染器：统一 YAML（唯一数据源，三层 schema_version=2.0）→ 实例配置 / supervisor 编排 / Caddy 路由。

输入：mcp-suite.yaml（meta/config/runtime 三层；本脚本只读 meta.schema_version 门禁 + config 层，挂载只读）
旧 schema（无 meta.schema_version）直接报错，请先 tools/init-config.sh --migrate。
输出（默认 /run/mcp-suite/rendered，建议 tmpfs，凭证不落盘）：
  instances/<service>-<instance>/mcp.config.json   # launcher 契约（MCP_SUITE_CONFIG 指向）
  supervisor/conf.d/mcp.conf                        # Caddy + N 实例 supergateway 程序段
  caddy/Caddyfile                                   # listen 端口 + /mcp/<route> 反代 + /healthz

多实例语义：services.<name>.instances[] 为同一插件的多站点（不同 baseUrl/凭证），
endpoints[] 把 (service, instance) 绑定到端口/路由/传输协议/只读测试。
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

# launcher 契约：services.<name> 段字段（与 ai-mcp mcp.config.sample.json 对齐）
def service_section(name, spec, inst):
    """inst 为 instances[] 中的一条；返回该实例的 services.<name> 段。"""
    def pick(k, default=None):
        v = (inst or {}).get(k, spec.get(k))
        return v if v is not None else default
    if name == "gerrit":
        return {"enabled": True, "baseUrl": pick("base_url"), "instanceName": pick("instance_name", "Gerrit"),
                "username": pick("username"), "httpPassword": pick("http_password"), "instances": []}
    if name == "github":
        return {"enabled": True, "baseUrl": pick("base_url", spec.get("base_url", "https://github.com")), "pat": pick("pat"), "scope": pick("scope", "")}
    if name == "jenkins":
        return {"enabled": True, "baseUrl": pick("base_url"), "username": pick("username"), "apiToken": pick("api_token"),
                "readOnly": bool(pick("read_only", True)), "instances": []}
    if name == "atlassian":
        return {"enabled": True, "deployment": pick("deployment", "cloud"), "jiraBaseUrl": pick("jira_base_url"),
                "confluenceBaseUrl": pick("confluence_base_url"), "email": pick("email"),
                "personalAccessToken": pick("pat"), "confluencePersonalAccessToken": pick("confluence_pat", ""),
                "projectScope": pick("project_scope", []), "spaceScope": pick("space_scope", [])}
    raise SystemExit(f"未知服务类型: {name}")


def main():
    if len(sys.argv) != 3:
        raise SystemExit("用法: render-config.py <mcp-suite.yaml> <out_dir>")
    yaml_path, out_dir = sys.argv[1], sys.argv[2]
    doc = yaml.safe_load(open(yaml_path, encoding="utf-8"))
    meta = doc.get("meta", {})
    if str(meta.get("schema_version", "")) != "2.0":
        raise SystemExit("旧 schema（meta.schema_version != \"2.0\"）：请先执行 tools/init-config.sh --migrate 迁移为三层结构")
    cfg = doc.get("config", {})
    if not isinstance(cfg, dict) or not cfg:
        raise SystemExit("缺少 config 层（三层 schema：meta/config/runtime）")
    services = cfg.get("services", {})
    endpoints = cfg.get("endpoints", [])
    if not endpoints:
        raise SystemExit("config.endpoints 为空：至少需要一条 MCP 端点")
    listen = int(cfg.get("listen", 8888))

    inst_dir = os.path.join(out_dir, "instances")
    sup_dir = os.path.join(out_dir, "supervisor", "conf.d")
    caddy_dir = os.path.join(out_dir, "caddy")
    for d in (inst_dir, sup_dir, caddy_dir):
        os.makedirs(d, exist_ok=True)

    listen_port = listen
    programs, routes = [], []
    for idx, ep in enumerate(endpoints):
        name, inst_id = ep["service"], ep.get("instance", "default")
        spec = services.get(name)
        if not spec:
            raise SystemExit(f"endpoints 引用了未定义服务: {name}")
        instances = spec.get("instances") or [spec]  # 无 instances 段 = 单站点（spec 自身即凭证）
        inst = next((i for i in instances if (i.get("id", "default") == inst_id or i is spec)), None)
        if inst is None:
            raise SystemExit(f"服务 {name} 无实例 {inst_id}")
        port = int(ep.get("port", listen))
        transport = {"streamable-http": "streamableHttp", "streamablehttp": "streamableHttp",
                     "sse": "sse", "ws": "ws", "stdio": "stdio"}.get(
            str(ep.get("transport", "streamable-http")).lower(), "streamableHttp")
        route = ep.get("route", f"/mcp/{name}" if inst_id == "default" else f"/mcp/{name}-{inst_id}")

        cfg = {"configVersion": 1, "services": {name: service_section(name, spec, inst)}}
        rel = f"{name}-{inst_id}"
        cdir = os.path.join(inst_dir, rel)
        os.makedirs(cdir, exist_ok=True)
        cpath = os.path.join(cdir, "mcp.config.json")
        with open(cpath, "w", encoding="utf-8") as f:
            json.dump(cfg, f, ensure_ascii=False, indent=2)
        os.chmod(cpath, 0o600)

        cmd = LAUNCHERS[name]
        program_id = f"mcp-{rel}"
        env = f'MCP_SUITE_CONFIG="{cpath}"'
        gw_port = 9001 + idx
        gw_cmd = f"/usr/local/bin/supergateway --stdio '{cmd}' --outputTransport {transport} --port {gw_port} --baseUrl http://127.0.0.1:{gw_port}"
        programs.append(
            f'[program:{program_id}]\n'
            f'command=bash -c "exec {gw_cmd}"\n'
            f'environment={env}\n'
            f'directory=/opt/mcp/{name}\n'
            f'user=mcp\nautostart=true\nautorestart=true\nstartretries=5\n'
            f'stdout_logfile=/var/log/mcp-suite/{program_id}.log\n'
            f'stderr_logfile=/var/log/mcp-suite/{program_id}.err.log\n'
        )
        # supergateway streamableHttp 端点固定挂 /mcp：外部路由剥前缀改写到 /mcp
        routes.append(
            f"  handle {route}/* {{\n    rewrite * /mcp\n    reverse_proxy 127.0.0.1:{gw_port}\n  }}\n"
            f"  handle {route} {{\n    rewrite * /mcp\n    reverse_proxy 127.0.0.1:{gw_port}\n  }}\n")

    caddy_prog = (
        '[program:caddy]\n'
        f'command=/usr/bin/caddy run --config {caddy_dir}/Caddyfile --adapter caddyfile\n'
        'environment=XDG_DATA_HOME="/var/lib/caddy",XDG_CONFIG_HOME="/var/lib/caddy"\n'
        'user=mcp\nautostart=true\nautorestart=true\nstartretries=5\n'
        'stdout_logfile=/var/log/mcp-suite/caddy.log\n'
        'stderr_logfile=/var/log/mcp-suite/caddy.err.log\n'
    )
    with open(os.path.join(sup_dir, "mcp.conf"), "w", encoding="utf-8") as f:
        f.write(caddy_prog + "".join(programs))

    caddy = (
        f'{{\n  admin off\n}}\n\n'
        f':{listen} {{\n'
        + "".join(routes)
        + '  handle /healthz {\n    respond "ok" 200\n  }\n'
        + '  handle {\n    respond "mcp-suite: unknown route" 404\n  }\n'
        + "}\n"
    )
    with open(os.path.join(caddy_dir, "Caddyfile"), "w", encoding="utf-8") as f:
        f.write(caddy)
    print(f"[render] endpoints={len(endpoints)} listen={listen} → {out_dir}")


if __name__ == "__main__":
    main()
