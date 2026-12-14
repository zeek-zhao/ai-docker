#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""verify —— mcp-gw 测试引擎：按配置内嵌 tests（跟服务/实例走）逐项探测，全绿才通过。

用法: verify.py <mcp-gw.yaml> [--base <127.0.0.1>] [--timeout <秒>]
探针类型:
  http: GET {scheme}://127.0.0.1:{listen}{path}，校验 expect_status / expect_contains
  mcp : 对 {path} 做 streamableHttp JSON-RPC：
        initialize → Mcp-Session-Id → op=tools_list|tools_call（expect_contains 在结果文本中 grep）
内置自检: GET /healthz == 200（网关入口功能，不属于配置测试段）
输出: [PASS]/[FAIL]/[SKIP] 逐项 + 汇总；FAIL>0 时 exit 1
"""
import argparse
import json
import sys
import urllib.error
import urllib.request

import yaml


def http_get(url, timeout, insecure=True):
    req = urllib.request.Request(url, method="GET")
    ctx = _ssl_ctx(insecure)
    try:
        with urllib.request.urlopen(req, timeout=timeout, context=ctx) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return 0, str(e)


def _ssl_ctx(insecure):
    import ssl
    if insecure:
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        return ctx
    return None


class McpSession:
    """极简 streamableHttp JSON-RPC 客户端：initialize 握手拿 session id。"""

    def __init__(self, base_url, timeout):
        self.base_url = base_url
        self.timeout = timeout
        self.session = ""
        self.next_id = 0

    def _post(self, payload, session=True):
        headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
        if session and self.session:
            headers["Mcp-Session-Id"] = self.session
        req = urllib.request.Request(self.base_url, data=json.dumps(payload).encode(), headers=headers, method="POST")
        ctx = _ssl_ctx(True)
        with urllib.request.urlopen(req, timeout=self.timeout, context=ctx) as r:
            sid = r.headers.get("Mcp-Session-Id", "")
            if sid:
                self.session = sid
            body = r.read().decode("utf-8", "replace")
        # 响应可能是 SSE（data: 行）或纯 JSON
        if body.lstrip().startswith("{"):
            return json.loads(body)
        for line in body.splitlines():
            if line.startswith("data:"):
                data = line[5:].strip()
                if data and data != "[DONE]":
                    return json.loads(data)
        return {}

    def rpc(self, method, params=None):
        self.next_id += 1
        payload = {"jsonrpc": "2.0", "id": self.next_id, "method": method}
        if params is not None:
            payload["params"] = params
        return self._post(payload)

    def initialize(self):
        r = self.rpc("initialize", {"protocolVersion": "2024-11-05",
                                    "capabilities": {},
                                    "clientInfo": {"name": "mcp-gw-verify", "version": "1.0"}})
        # initialized 通知（无 id，不期待响应）
        try:
            self._post({"jsonrpc": "2.0", "method": "notifications/initialized"})
        except Exception:
            pass
        return r


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("yaml", nargs="?", help="mcp-gw 配置文件（--probe-file 模式可省略）")
    ap.add_argument("--base", default="127.0.0.1")
    ap.add_argument("--timeout", type=int, default=15)
    ap.add_argument("--probe-file", help="单探针模式：JSON 文件（单对象或数组），项含 {type,url,expect_status,expect_contains,op,tool,args}")
    args = ap.parse_args()
    if args.probe_file and not args.yaml:
        args.yaml = "/dev/null"

    doc = yaml.safe_load(open(args.yaml, encoding="utf-8")) if args.yaml != "/dev/null" else None
    cfg = (doc.get("config") if doc else None) or {}
    listen = int(cfg.get("listen", 8888))
    scheme = str(cfg.get("scheme", "https")).lower()
    root = f"{scheme}://{args.base}:{listen}"
    timeout = args.timeout

    passed, failed = [], []

    def record(tag, ok, detail=""):
        (passed if ok else failed).append(tag)
        mark = "PASS" if ok else "FAIL"
        line = f"[{mark}] {tag}"
        if detail:
            line += f" —— {detail}"
        print(line)

    # 内置网关自检（probe 单探针模式跳过）
    if not args.probe_file:
        code, body = http_get(f"{root}/healthz", timeout)
        record("gateway/healthz", code == 200, f"status={code}")

    def run_http(tag, url, expect_status, expect_contains):
        code, body = http_get(url, timeout)
        if expect_status is not None and code != int(expect_status):
            return record(tag, False, f"status={code}（期望 {expect_status}）")
        if expect_contains and expect_contains not in body:
            return record(tag, False, f"body 不含 {expect_contains!r}（前 120 字：{body[:120]!r}）")
        return record(tag, True, f"status={code}")

    def run_mcp(tag, url, op, tool, call_args, expect_contains):
        try:
            sess = McpSession(url, timeout)
            init = sess.initialize()
            if not init:
                return record(tag, False, "initialize 无响应")
            if op == "initialize":
                info = json.dumps(init, ensure_ascii=False)
                if "error" in init and init.get("error"):
                    return record(tag, False, f"initialize 返回错误: {json.dumps(init['error'], ensure_ascii=False)[:120]}")
                ok = (not expect_contains) or expect_contains in info
                return record(tag, ok, f"serverInfo={info[:120]}")
            if op == "tools_list":
                r = sess.rpc("tools/list")
                tools = r.get("result", {}).get("tools", [])
                names = ",".join(t.get("name", "") for t in tools)[:200]
                ok = bool(tools) and ((not expect_contains) or expect_contains in json.dumps(r, ensure_ascii=False))
                return record(tag, ok, f"tools=[{names}]")
            r = sess.rpc("tools/call", {"name": tool, "arguments": call_args or {}})
            text = json.dumps(r, ensure_ascii=False)
            ok = "error" not in r and ((not expect_contains) or expect_contains in text)
            return record(tag, ok, text[:160])
        except Exception as e:
            return record(tag, False, f"异常: {e}")

    if args.probe_file:
        import json as _json
        probes = _json.load(open(args.probe_file, encoding="utf-8"))
        if isinstance(probes, dict):
            probes = [probes]
        for i, t in enumerate(probes):
            ttype = str(t.get("type", "http")).lower()
            url = str(t.get("url", ""))
            if ttype == "http":
                run_http(f"probe[{i}]", url, t.get("expect_status", 200), t.get("expect_contains"))
            else:
                run_mcp(f"probe[{i}]", url, str(t.get("op", "tools_list")), t.get("tool"), t.get("args"), t.get("expect_contains"))
        print(f"\n[verify] 汇总：PASS={len(passed)} FAIL={len(failed)}")
        if failed:
            print("[verify] 失败项：" + "; ".join(failed))
            sys.exit(1)
        print("[verify] 结果：全部通过")
        return

    for name, spec in sorted((cfg.get("services") or {}).items()):
        for inst in spec.get("instances") or []:
            iid = str(inst.get("id", "main"))
            ep = inst.get("endpoint") or {}
            route = str(ep.get("route", ""))
            port = ep.get("port")
            # 实例级 tests
            tests = inst.get("tests") or []
            for i, t in enumerate(tests):
                ttype = str(t.get("type", "http")).lower()
                tag = f"{name}/{iid}.tests[{i}]"
                if ttype == "http":
                    run_http(tag, f"{root}{t.get('path', route)}", t.get("expect_status", 200), t.get("expect_contains"))
                else:
                    run_mcp(tag, f"{root}{t.get('path', route)}", str(t.get("op", "tools_list")),
                            t.get("tool"), t.get("args"), t.get("expect_contains"))
            # 服务级 tests 对该实例执行
            for i, t in enumerate(spec.get("tests") or []):
                ttype = str(t.get("type", "http")).lower()
                tag = f"{name}.tests[{i}]@{iid}"
                if ttype == "http":
                    run_http(tag, f"{root}{t.get('path', route)}", t.get("expect_status", 200), t.get("expect_contains"))
                else:
                    run_mcp(tag, f"{root}{t.get('path', route)}", str(t.get("op", "tools_list")),
                            t.get("tool"), t.get("args"), t.get("expect_contains"))

    print(f"\n[verify] 汇总：PASS={len(passed)} FAIL={len(failed)}")
    if failed:
        print("[verify] 失败项：" + "; ".join(failed))
        sys.exit(1)
    print("[verify] 结果：全部通过")


if __name__ == "__main__":
    main()
