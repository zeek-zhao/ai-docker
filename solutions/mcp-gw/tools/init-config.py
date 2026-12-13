#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""init-config —— mcp-gw 统一配置生成 / 旧快照迁移（schema v3.0，tests 跟服务走）

用法:
  init-config.py [--out <yaml>]                       # 交互式生成 v3 配置（600）
  init-config.py --from-legacy [--out <yaml>] <旧yaml> # 旧 schema 2.0（services/endpoints 分离）→ v3 迁移
  init-config.py --from-backup [--out <yaml>]          # 从备份仓 mcp/ 目录拉最新 RSZ 旧快照 → 迁移
迁移时为每实例自动生成默认探针 tests=[{type:http, path:<route>, expect_status:200}]；
服务级 tests 置空 []（语义探针由用户后补）。生成后自动跑 validate-config.sh。
stdin 支持管道喂答案（每行一个回答，空行=回车默认），便于自动化测试。
"""
import copy
import datetime
import os
import socket
import subprocess
import sys

try:
    import yaml
except ImportError:
    sys.exit("需要 python3-yaml")

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_OUT = os.path.join(HERE, "deploy", "mcp-gw.yaml")
SERVICES = ("gerrit", "atlassian", "github", "jenkins")
EXAMPLE = os.path.join(HERE, "config", "mcp-gw.example.yaml")

NOW = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(timespec="seconds")


def ask(prompt, default=""):
    tail = default if default else ""
    try:
        ans = input(f"{prompt}" + (f" [{tail}]" if tail else "") + ": ").strip()
    except EOFError:
        ans = ""
    return ans if ans else default


def ask_bool(prompt, default=True):
    d = "Y/n" if default else "y/N"
    ans = ask(f"{prompt} ({d})", "y" if default else "n").lower()
    return ans in ("y", "yes", "1", "true")


def default_host():
    try:
        return socket.gethostname().split(".")[0]
    except Exception:
        return "my-host"


def default_ip():
    try:
        out = subprocess.run(["ip", "route", "get", "1.1.1.1"], capture_output=True, text=True, timeout=5).stdout
        if " src " in out:
            return out.split(" src ")[1].strip().split()[0]
    except Exception:
        pass
    return "127.0.0.1"


def build_meta(host, ip, generator):
    return {"schema_version": "3.0", "config_version": "1", "host": host, "ip": ip,
            "generated": NOW, "generator": generator}


def default_route(name, inst_id):
    return f"/mcp/{name}" if inst_id == "main" else f"/mcp/{name}-{inst_id}"


def instance_tests(route):
    """默认探针：mcp initialize 握手（streamableHttp 对 GET 返回 405 且随版本漂移，initialize 才是版本无关的功能探针）。"""
    return [{"type": "mcp", "path": route, "op": "initialize"}]


def validate_ready(doc):
    rc = subprocess.run(["bash", os.path.join(HERE, "tools", "validate-config.sh"), doc]).returncode
    if rc != 0:
        print("[init] 提示：以上 FAIL 多为骨架占位凭证（预期）；编辑补全真实值后再部署/推送备份。")


def write_doc(doc, out_path):
    os.makedirs(os.path.dirname(os.path.abspath(out_path)) or ".", exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        yaml.safe_dump(doc, f, allow_unicode=True, sort_keys=False, default_flow_style=False)
    os.chmod(out_path, 0o600)
    print(f"[init] 已生成 v3 配置（schema 3.0，tests 内嵌 service/instance）→ {out_path}")
    validate_ready(out_path)


def interactive(out_path):
    host = ask("主机短名（meta.host）", default_host())
    ip = ask("服务器 IP（meta.ip）", default_ip())
    listen = int(ask("对外端口（config.listen）", "8888") or 8888)
    scheme = ask("协议（config.scheme，https/http）", "https") or "https"
    image = ask("镜像引用（config.image，留空=GHCR final 别名）", "")
    repo = ask("备份仓（config.backup.repo）", "zeek-zhao/backup")
    bdir = ask("备份仓目录（config.backup.dir）", "mcp-gw")
    prefix = ask("快照前缀（config.backup.prefix）", "MCPGW")
    enabled = {}
    for svc in SERVICES:
        enabled[svc] = ask_bool(f"启用 {svc} 服务？", True)

    tmpl = yaml.safe_load(open(EXAMPLE, encoding="utf-8"))["config"]["services"]
    services, port = {}, 9101
    for svc in SERVICES:
        if not enabled.get(svc):
            continue
        spec = copy.deepcopy(tmpl[svc])
        keep = []
        for inst in spec.get("instances") or []:
            iid = str(inst.get("id", "main"))
            if spec.get("instances") and not ask_bool(f"  {svc} 实例 {iid} 纳入？", True):
                continue
            for k, v in sorted(inst.items()):
                if k in ("id", "endpoint", "tests") or not isinstance(v, str):
                    continue
                inst[k] = ask(f"  {svc}/{iid}.{k}", v)
            route = default_route(svc, iid)
            inst["endpoint"] = {"port": port, "route": route, "transport": "streamable-http"}
            inst["tests"] = instance_tests(route)
            port += 1
            keep.append(inst)
        if spec.get("instances") is not None:
            spec["instances"] = keep
            if not keep:
                continue
        services[svc] = spec
    if not services:
        sys.exit("[init] 未启用任何服务，中止生成")

    doc = {"meta": build_meta(host, ip, "init-config"),
           "config": {"listen": listen, "scheme": scheme, "image": image,
                      "backup": {"repo": repo, "dir": bdir, "prefix": prefix},
                      "services": services}}
    write_doc(doc, out_path)


def migrate(old_path, out_path):
    old = yaml.safe_load(open(old_path, encoding="utf-8"))
    meta_old = old.get("meta", {}) or {}
    cfg_old = old.get("config", {}) or {}
    old_services = cfg_old.get("services") or {}
    old_eps = cfg_old.get("endpoints") or []
    ep_map = {}
    for ep in old_eps:
        key = (str(ep.get("service")), str(ep.get("instance", "main")))
        ep_map[key] = ep

    services = {}
    port_cursor = [9100]  # 新栈端口自洽：全局实例序递增，不依赖旧端口值
    for name, spec in old_services.items():
        spec = copy.deepcopy(spec)
        raw_insts = spec.get("instances")
        if isinstance(raw_insts, dict):
            # 旧 2.0 dict 形态 {id: {...}} → list[{id,...}]
            raw_insts = [dict(v, id=k) for k, v in raw_insts.items()]
        elif raw_insts is None:
            raw_insts = [{k: v for k, v in spec.items()
                          if k not in ("version", "mcp_py_version", "deployment", "tests")}]
        insts = raw_insts
        new_insts = []
        for inst in insts:
            iid = str(inst.get("id", "main"))
            old_ep = ep_map.get((name, iid), {})
            port_cursor[0] += 1
            port = port_cursor[0]
            route = str(old_ep.get("path") or default_route(name, iid))
            transport = str(old_ep.get("transport", "streamable-http"))
            inst["endpoint"] = {"port": port, "route": route, "transport": transport}
            inst["tests"] = instance_tests(route)
            new_insts.append(inst)
        spec["instances"] = new_insts
        spec.setdefault("tests", [])
        services[name] = spec

    doc = {"meta": build_meta(str(meta_old.get("host", "") or default_host()),
                              str(meta_old.get("ip", "") or default_ip()),
                              "init-config --from-legacy"),
           "config": {"listen": int(meta_old.get("listen", cfg_old.get("listen", 8888)) or 8888),
                      "scheme": "https",
                      "image": str(meta_old.get("image", "") or cfg_old.get("image", "") or ""),
                      "backup": {"repo": "zeek-zhao/backup", "dir": "mcp-gw", "prefix": "MCPGW"},
                      "services": services}}
    write_doc(doc, out_path)
    print(f"[migrate] 旧快照已迁移为 v3（instances tests 自动生成）→ {out_path}")


def main():
    args = sys.argv[1:]
    out, mode, src = DEFAULT_OUT, "interactive", None
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--out":
            out = args[i + 1]; i += 2
        elif a == "--from-legacy":
            mode = "legacy"; i += 1
        elif a == "--from-backup":
            mode = "backup"; i += 1
        else:
            src = a; i += 1
    if mode == "legacy":
        if not src:
            sys.exit("用法: init-config.py --from-legacy [--out <yaml>] <旧yaml>")
        migrate(src, out)
    elif mode == "backup":
        legacy = os.path.join(HERE, "deploy", ".legacy-snapshot.yaml")
        rc = subprocess.run(["bash", os.path.join(HERE, "tools", "fetch-legacy.sh"), "--out", legacy]).returncode
        if rc != 0:
            sys.exit("[init] 备份仓旧快照拉取失败")
        migrate(legacy, out)
    else:
        interactive(out)


if __name__ == "__main__":
    main()
