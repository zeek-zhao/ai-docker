#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
init-config.sh —— mcp-suite 三层配置交互式生成 / 旧格式迁移（v1.0 · 2026-12-12）
用法:
  init-config.sh [--out <yaml>]                # 交互式逐项提示，生成三层 mcp-suite.yaml（600）
  init-config.sh --migrate [--out <yaml>] <旧yaml>   # 旧 schema（meta.listen 顶层 services/endpoints）平移为三层
生成后自动跑 validate-config.sh：骨架占位凭证会 FAIL 属预期（编辑补全后再部署）。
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
DEFAULT_OUT = os.path.join(HERE, "deploy", "mcp-suite.yaml")
SERVICES = ("gerrit", "atlassian", "github", "jenkins")
SERVICE_TEMPLATE = yaml.safe_load(open(os.path.join(HERE, "config", "mcp-suite.example.yaml"), encoding="utf-8"))["config"]["services"]

NOW = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(timespec="seconds")


def ask(prompt, default="", secret=False):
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
        for tok in out.split():
            if tok == "src":
                return out.split("src")[1].strip().split()[0]
    except Exception:
        pass
    return "127.0.0.1"


def build_runtime_skeleton():
    return {"updated": NOW, "image_resolved": "", "last_deploy": "", "endpoints_health": {}}


def build_meta(host, ip, generator):
    return {
        "schema_version": "2.0",
        "config_version": "1",
        "host": host,
        "ip": ip,
        "generated": NOW,
        "generator": generator,
    }


def interactive(out_path):
    host = ask("主机短名（meta.host）", default_host())
    ip = ask("服务器 IP（meta.ip）", default_ip())
    listen = int(ask("对外端口（config.listen）", "8888") or 8888)
    image = ask("镜像引用（config.image，留空=GHCR final 别名）", "")
    enabled = {}
    for svc in SERVICES:
        enabled[svc] = ask_bool(f"启用 {svc} 服务？", True)

    services = {}
    endpoints = []
    port = 9101
    for svc in SERVICES:
        if not enabled.get(svc):
            continue
        spec = copy.deepcopy(SERVICE_TEMPLATE[svc])
        insts = spec.get("instances") or [spec]
        keep_insts = []
        for inst in insts:
            iid = str(inst.get("id", "default"))
            if len(insts) > 1 or not spec.get("instances"):
                pass
            if insts is not None and spec.get("instances"):
                if not ask_bool(f"  {svc} 实例 {iid} 纳入？", True):
                    continue
            for k, v in sorted(inst.items()):
                if k == "id" or not isinstance(v, str):
                    continue
                new = ask(f"  {svc}/{iid}.{k}", v)
                inst[k] = new
            keep_insts.append(inst)
        if spec.get("instances") is not None:
            spec["instances"] = keep_insts
            if not keep_insts:
                continue
        services[svc] = spec
        for inst in keep_insts:
            iid = str(inst.get("id", "default"))
            endpoints.append({"service": svc, "instance": iid, "port": port,
                              "transport": "streamable-http", "test": f"{svc} 冒烟"})
            port += 1
    if not endpoints:
        sys.exit("[init] 未启用任何服务，中止生成")

    doc = {
        "meta": build_meta(host, ip, "init-config.sh"),
        "config": {"listen": listen, "image": image, "services": services, "endpoints": endpoints},
        "runtime": build_runtime_skeleton(),
    }
    write_doc(doc, out_path)


def migrate(old_path, out_path):
    old = yaml.safe_load(open(old_path, encoding="utf-8"))
    meta_old = old.get("meta", {}) or {}
    cfg_old = {
        "listen": int(meta_old.get("listen", 8888)),
        "image": str(meta_old.get("image", "") or ""),
        "services": old.get("services", {}) or {},
        "endpoints": old.get("endpoints", []) or [],
    }
    doc = {
        "meta": build_meta(str(meta_old.get("host", "") or default_host()),
                           str(meta_old.get("ip", "") or default_ip()),
                           "init-config.sh --migrate"),
        "config": cfg_old,
        "runtime": build_runtime_skeleton(),
    }
    write_doc(doc, out_path)
    print(f"[migrate] 已平移旧 schema → {out_path}")


def write_doc(doc, out_path):
    os.makedirs(os.path.dirname(out_path) or ".", exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        yaml.safe_dump(doc, f, allow_unicode=True, sort_keys=False, default_flow_style=False)
    os.chmod(out_path, 0o600)
    print(f"[init] 已生成三层配置（schema 2.0）→ {out_path}")
    rc = subprocess.run(["bash", os.path.join(HERE, "tools", "validate-config.sh"), out_path]).returncode
    if rc != 0:
        print("[init] 提示：以上 FAIL 多为骨架占位凭证（预期）；编辑补全真实值后再部署/推送备份。")


def main():
    args = sys.argv[1:]
    out = DEFAULT_OUT
    migrate_mode = False
    src = None
    i = 0
    while i < len(args):
        if args[i] == "--out":
            out = args[i + 1]; i += 2
        elif args[i] == "--migrate":
            migrate_mode = True; i += 1
        else:
            src = args[i]; i += 1
    if migrate_mode:
        if not src:
            sys.exit("用法: init-config.sh --migrate [--out <yaml>] <旧yaml>")
        migrate(src, out)
    else:
        interactive(out)


if __name__ == "__main__":
    main()
