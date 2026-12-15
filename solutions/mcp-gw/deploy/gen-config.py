#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""gen-config.py —— mcp-gw 部署配置生成器（v24 SV-1，决议 A 三步问卷配套）。

定位（口径注明）：services.<类型>.instances[] 为动态嵌套结构（实例数随问卷
变化），不适合 envsubst 模板口径；installer-lib 在 ins_render_compose 后的
ins_render_solution_config 钩子中以 python3 执行本脚本（新增 python3 yaml
生成步骤），问卷引擎其余渲染管线（compose/.env）不变。

输入：问卷答案环境变量（DEPLOY_MCPGW_*，契约见 deploy/questions.yaml
multi-instance 项；INS_SOLUTION_DIR / DEPLOY_CONFIG_FILE 由 installer 导出）。
输出：DEPLOY_CONFIG_FILE（默认部署目录 config.yaml，0600，挂载
/run/config/mcp-gw.yaml:ro），结构与 solutions/mcp-gw/config/mcp-gw.example.yaml
v3（schema_version=3.0）同构；服务版本锁定值与 example.yaml 现役值一致
（唯一事实源迁移由后续任务承接，此处对齐现役）。

唯一来源原则：类型清单/凭证字段/端口基准均从 questions.yaml multi-instance
项读取，不在本脚本复制第二套问卷契约。
"""
import datetime
import os
import re
import socket
import sys

import yaml

# 服务级锁定/派生信息（与 config/mcp-gw.example.yaml v3 一致）
SERVICE_META = {
    "gerrit": {"version": "1.0.8", "mcp_py_version": "1.30.0"},
    "atlassian": {"version": "0.23.1", "deployment": "cloud"},
    "github": {"version": "v2.1.0"},
    "jenkins": {"version": "1.0.3"},
}
PLACEHOLDER_RE = re.compile(r"^\s*<.*>\s*$")


def die(msg):
    sys.stderr.write("[gen-config][错误] %s\n" % msg)
    sys.exit(2)


def env(name, required=True, default=None):
    val = os.environ.get(name)
    if val is None or val == "":
        if default is not None:
            return default
        if required:
            die("缺问卷答案环境变量 %s（问卷未完成或 env 覆盖缺失）" % name)
        return None
    return val


def load_multi_spec(solution_dir):
    path = os.path.join(solution_dir, "questions.yaml")
    try:
        with open(path, encoding="utf-8") as fh:
            doc = yaml.safe_load(fh)
    except Exception as exc:
        die("读取 questions.yaml 失败: %s" % exc)
    for q in doc.get("questions") or []:
        if q.get("type") == "multi-instance":
            return q
    die("questions.yaml 缺 multi-instance 问卷项")


def main():
    solution_dir = os.environ.get("INS_SOLUTION_DIR")
    if not solution_dir:
        die("缺 INS_SOLUTION_DIR（由 installer-lib 导出）")
    spec = load_multi_spec(solution_dir)
    types_decl = [str(t) for t in spec["types"]]
    count_prefix = spec["count"]["var_prefix"]
    count_default = int(spec["count"]["default"])
    instances_max = int(spec["instances_max"])
    port_prefix = spec["port"]["var_prefix"]
    port_base = int(spec["port"]["base"])
    cred_prefix = spec["cred_var_prefix"]
    per_type = spec["per_type_credentials"]

    # 步骤①：类型清单（归一为声明序）
    raw = env(spec["var"])
    tokens = [t.strip().lower() for t in raw.split(",") if t.strip()]
    unknown = [t for t in tokens if t not in types_decl]
    if unknown:
        die("%s 含未声明类型: %s（可选 %s）" % (spec["var"], ",".join(unknown), ",".join(types_decl)))
    selected = [t for t in types_decl if t in tokens]
    if not selected:
        die("%s 为空" % spec["var"])

    listen = int(env("DEPLOY_LISTEN_PORT", required=True, default="8888"))
    host = socket.gethostname()
    try:
        _s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        _s.connect(("1.1.1.1", 53))
        ip = _s.getsockname()[0]
        _s.close()
    except Exception:
        ip = "127.0.0.1"
    generated = datetime.datetime.now().astimezone().isoformat(timespec="seconds")

    services = {}
    seen_ports = {}
    total_instances = 0
    for t in selected:
        tu = t.upper()
        count_var = "%s%s" % (count_prefix, tu)
        count = int(env(count_var, required=False, default=str(count_default)))
        if count < 1 or count > instances_max:
            die("%s=%d 超出 1..%d" % (count_var, count, instances_max))
        smeta = dict(SERVICE_META.get(t, {}))
        smeta["tests"] = []
        instances = []
        for n in range(1, count + 1):
            port_var = "%s%s_%d" % (port_prefix, tu, n)
            port = int(env(port_var, required=False, default=str(port_base)))
            if not (1 <= port <= 65535):
                die("%s=%d 非法端口" % (port_var, port))
            if port in seen_ports:
                die("端口冲突：%s 与 %s 同端口 %d" % (port_var, seen_ports[port], port))
            seen_ports[port] = port_var
            inst = {"id": "main" if n == 1 else "%s-%d" % (t, n)}
            for f in per_type[t]:
                cred_var = "%s%s_%s_%d" % (cred_prefix, tu, f["var_suffix"], n)
                val = env(cred_var)
                if PLACEHOLDER_RE.match(val):
                    die("%s 仍是占位符，请提供真实值" % cred_var)
                inst[f["field"]] = val
            route = "/mcp/%s" % t if n == 1 else "/mcp/%s-%d" % (t, n)
            inst["endpoint"] = {"port": port, "route": route, "transport": "streamable-http"}
            inst["tests"] = [{"type": "http", "path": route, "expect_status": 200}]
            instances.append(inst)
            total_instances += 1
        smeta["instances"] = instances
        services[t] = smeta

    out_path = os.environ.get("DEPLOY_CONFIG_FILE") or os.path.join(
        os.environ.get("DEPLOY_DIR", "."), "config.yaml")
    doc_out = {
        "meta": {
            "schema_version": "3.0",
            "config_version": "1",
            "host": host,
            "ip": ip,
            "generated": generated,
            "generator": "installer-gen-config（v24 SV-1 三步问卷）",
        },
        "config": {
            "listen": listen,
            "scheme": "https",
            "image": "",
            "backup": {
                "repo": "zeek-zhao/backup",
                "dir": "mcp-gw",
                "prefix": "MCPGW",
            },
            "services": services,
        },
    }
    with open(out_path, "w", encoding="utf-8") as fh:
        yaml.dump(doc_out, fh, allow_unicode=True, sort_keys=False, default_flow_style=False)
    os.chmod(out_path, 0o600)
    print("[gen-config] %s 已生成（0600；%d 类型 / %d 实例；端口 %d 起）"
          % (out_path, len(selected), total_instances, port_base))


if __name__ == "__main__":
    main()
