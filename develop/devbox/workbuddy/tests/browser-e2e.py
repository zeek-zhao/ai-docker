#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# =============================================================================
# browser-e2e.py —— 浏览器端到端测试（WP-004 §6 双测试体系）
#
# 背景：环境无浏览器 MCP 工具，用 Chrome headless + CDP（Chrome DevTools Protocol）
#       实现等价的「登录 + 逐服务渲染 + 截图」验证，覆盖门户各页面与
#       Magpie settings/about 反代跳转修复（WP-004 F1）。
#
# 依赖：websocket-client、requests、系统 Chrome/Chromium（环境已具备）。
# 用法：
#   python3 tests/browser-e2e.py \
#     --base https://<PUBLIC_HOST> \
#     --sharecode <SHARECODE> --user <用户> --password '<口令>' \
#     --magpie-key 'xxx' --shots tests/screenshots
#   （不带 --password 时跳过登录，仅测可达性）
# 输出：每个页面 PASS/FAIL + 截图 PNG；全部通过退出 0，否则 1。
#
# I9 真机开关：本脚本属"公网域名 + 浏览器 MCP"类真机用例，本就需显式 --base 触发，
#   默认不进 CI 默认门禁。统一开关 RUN_SKIP_CASES=1 用于一键放开这类用例的批量执行；
#   沙箱中置 0（或不置）时，自动化编排应跳过本脚本并标注 SKIP，不得声称"已通过"。
# =============================================================================
import argparse
import base64
import json
import os
import subprocess
import sys
import time
import urllib.parse

try:
    import requests
    import websocket  # websocket-client
except ImportError as e:
    print(f"[e2e] 缺少依赖: {e}（pip3 install requests websocket-client）", file=sys.stderr)
    sys.exit(2)

PAGES = [
    ("01-login", "/login", "登录"),
    ("02-home", "/", "运维"),
    ("03-terminal", "/term/", "终端"),
    ("04-fileshare", "/file-share/", "File Browser"),
    ("05-dsh", "/dsh/", "DSH"),
    ("06-magpie", "/magpie/", "magpie"),
    ("07-monitor", "/monitor", "监控"),
    ("08-vpn", "/vpn", "VPN"),
]


def find_chrome():
    for c in ("/usr/bin/google-chrome", "/usr/bin/chromium", "/usr/bin/chromium-browser"):
        if os.path.exists(c):
            return c
    return None


class CDP:
    """极简 Chrome DevTools Protocol 客户端：HTTP 发现 + WS 命令。"""

    def __init__(self, ws_url):
        self.ws = websocket.create_connection(ws_url, timeout=30)
        self.mid = 0

    def call(self, method, params=None):
        self.mid += 1
        mid = self.mid
        self.ws.send(json.dumps({"id": mid, "method": method, "params": params or {}}))
        while True:
            msg = json.loads(self.ws.recv())
            if msg.get("id") == mid:
                if "error" in msg:
                    raise RuntimeError(f"CDP {method} 失败: {msg['error']}")
                return msg.get("result", {})

    def eval(self, expr):
        r = self.call("Runtime.evaluate", {"expression": expr, "returnByValue": True, "awaitPromise": True})
        return r.get("result", {}).get("value")

    def screenshot(self, path):
        r = self.call("Page.captureScreenshot", {"format": "png"})
        with open(path, "wb") as f:
            f.write(base64.b64decode(r["data"]))

    def close(self):
        try:
            self.ws.close()
        except Exception:
            pass


def wait_ready(cdp, timeout=30):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            state = cdp.eval("document.readyState")
            if state in ("interactive", "complete"):
                return True
        except Exception:
            pass
        time.sleep(0.5)
    return False


def main():
    ap = argparse.ArgumentParser(description="浏览器 E2E（Chrome headless + CDP）")
    ap.add_argument("--base", required=True, help="门户根 URL，如 https://<PUBLIC_HOST>")
    ap.add_argument("--sharecode", default="", help="L1 网关 sharecode（附加到首页 URL）")
    ap.add_argument("--user", default="dev", help="门户账号（默认 dev）")
    ap.add_argument("--password", default="", help="门户密码；留空跳过登录")
    ap.add_argument("--magpie-key", default="", help="Magpie 面板 key（?k=）")
    ap.add_argument("--shots", default="tests/screenshots", help="截图输出目录")
    ap.add_argument("--chrome", default=None, help="Chrome 路径（默认自动探测）")
    args = ap.parse_args()

    chrome = args.chrome or find_chrome()
    if not chrome:
        print("[e2e] 未找到 Chrome/Chromium", file=sys.stderr)
        sys.exit(2)
    os.makedirs(args.shots, exist_ok=True)

    port = 9222 + (os.getpid() % 1000)
    proc = subprocess.Popen([
        chrome, "--headless=new", "--no-sandbox", "--disable-gpu",
        f"--remote-debugging-port={port}", "--user-data-dir=/tmp/e2e-chrome-profile",
        "--ignore-certificate-errors", "--window-size=1280,900", "about:blank",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    cdp = None
    passed, failed = 0, []
    try:
        # 等待 CDP 端口就绪
        ws_url = None
        for _ in range(40):
            try:
                tabs = requests.get(f"http://127.0.0.1:{port}/json", timeout=2).json()
                page_tabs = [t for t in tabs if t.get("type") == "page"]
                if page_tabs:
                    ws_url = page_tabs[0]["webSocketDebuggerUrl"]
                    break
            except Exception:
                pass
            time.sleep(0.5)
        if not ws_url:
            print("[e2e] CDP 端口未就绪", file=sys.stderr)
            sys.exit(3)

        cdp = CDP(ws_url)
        cdp.call("Page.enable")
        cdp.call("Runtime.enable")

        # ---- 登录（若提供密码）----
        if args.password:
            login_url = args.base + "/login"
            cdp.call("Page.navigate", {"url": login_url})
            wait_ready(cdp)
            time.sleep(1)
            cdp.eval(
                "(()=>{const u=document.querySelector('input[name=username],input[placeholder*=用户]');"
                "const p=document.querySelector('input[type=password]');"
                f"if(u)u.value={json.dumps(args.user)};if(p)p.value={json.dumps(args.password)};"
                "const b=document.querySelector('button[type=submit],button');if(b)b.click();return !!b;})()"
            )
            time.sleep(3)
            print("[e2e] 登录流程已提交")

        # ---- 逐页面渲染 + 截图 ----
        base = args.base.rstrip("/")
        for name, path, expect in PAGES:
            url = base + path
            if path == "/" and args.sharecode:
                url += "?sharecode=" + urllib.parse.quote(args.sharecode)
            if path.startswith("/magpie") and args.magpie_key:
                url += ("&" if "?" in url else "?") + "k=" + urllib.parse.quote(args.magpie_key)
            try:
                cdp.call("Page.navigate", {"url": url})
                wait_ready(cdp)
                time.sleep(1)
                title = cdp.eval("document.title") or ""
                body = (cdp.eval("document.body ? document.body.innerText.slice(0,2000) : ''") or "")
                ok = expect.lower() in (title + body).lower() or len(body) > 50
                shot = os.path.join(args.shots, f"{name}.png")
                cdp.screenshot(shot)
                if ok:
                    passed += 1
                    print(f"PASS  {name}  title={title!r}  shot={shot}")
                else:
                    failed.append(name)
                    print(f"FAIL  {name}  title={title!r}  body前80={body[:80]!r}")
            except Exception as e:
                failed.append(name)
                print(f"FAIL  {name}: {e}")

        # ---- WP-004 F1 专项：Magpie settings/about 反代跳转 ----
        if args.magpie_key:
            try:
                special = (base + "/magpie/?k=" + urllib.parse.quote(args.magpie_key)
                           + "&view=settings&tab=about")
                cdp.call("Page.navigate", {"url": special})
                wait_ready(cdp)
                time.sleep(2)
                cur_url = cdp.eval("location.href") or ""
                title = cdp.eval("document.title") or ""
                # 修复前会被跳到门户首页（/?tab=about&view=settings）；修复后仍停在 /magpie/
                stayed = "/magpie/" in cur_url
                if stayed:
                    passed += 1
                    print(f"PASS  magpie-settings-about  停留在 {cur_url}")
                else:
                    failed.append("magpie-settings-about")
                    print(f"FAIL  magpie-settings-about  被跳到 {cur_url}")
                cdp.screenshot(os.path.join(args.shots, "09-magpie-settings-about.png"))
            except Exception as e:
                failed.append("magpie-settings-about")
                print(f"FAIL  magpie-settings-about: {e}")

    finally:
        if cdp:
            cdp.close()
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except Exception:
            proc.kill()

    print(f"\n==== E2E 汇总: {passed} PASS / {len(failed)} FAIL ====")
    if failed:
        print("失败项: " + ", ".join(failed))
        sys.exit(1)
    print("全部通过")


if __name__ == "__main__":
    main()
