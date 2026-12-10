#!/usr/bin/env python3
# =============================================================================
# mock-tailscale-api.py —— Tailscale 管理 API v2 模拟器（v10 4B，隔离测试专用）
# 能力：
#   1) GET  /tailnet/-/devices  —— 返回由 --state JSON 文件定义的设备清单（每次请求重读，测试可在轮次间改状态）
#   2) DELETE /device/<id>      —— 记录删除请求到 <state>.deletions.jsonl，返回 204
#   3) 认证：Authorization: Bearer <token>（--token 指定）；不匹配 → 401
#   4) 故障注入：--fail-500 N（前 N 次 GET 返回 500）；--fail-timeout（GET 挂起 30s）
# 用法：mock-tailscale-api.py --port 8199 --token testkey --state devices.json [--fail-500 1]
# state 文件格式：{"devices":[{"id","name","connected","lastSeen"}, ...]}
# =============================================================================
import argparse
import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ARGS = None
LOCK = threading.Lock()
FAIL_COUNTER = {"get": 0}


def load_state():
    with LOCK:
        with open(ARGS.state, encoding="utf-8") as f:
            return json.load(f)


def record_delete(dev_id):
    """记录删除并从 state 中移除该设备（对齐真实 API：删除后 GET 不再返回）"""
    with LOCK:
        with open(ARGS.state + ".deletions.jsonl", "a", encoding="utf-8") as f:
            f.write(json.dumps({"deleted": dev_id, "at": time.time()}) + "\n")
        state = json.load(open(ARGS.state, encoding="utf-8"))
        state["devices"] = [d for d in state.get("devices", []) if str(d.get("id")) != str(dev_id)]
        json.dump(state, open(ARGS.state, "w", encoding="utf-8"))


class Handler(BaseHTTPRequestHandler):
    def _authed(self):
        auth = self.headers.get("Authorization", "")
        return auth == f"Bearer {ARGS.token}"

    def log_message(self, fmt, *a):  # 静默访问日志，测试输出保持干净
        pass

    def do_GET(self):
        if self.path.rstrip("/").endswith("/tailnet/-/devices") or self.path == "/tailnet/-/devices":
            if not self._authed():
                self._reply(401, {"message": "unauthorized"})
                return
            if ARGS.fail_500 and FAIL_COUNTER["get"] < ARGS.fail_500:
                FAIL_COUNTER["get"] += 1
                self._reply(500, {"message": "internal error (injected)"})
                return
            if ARGS.fail_timeout:
                time.sleep(30)
            self._reply(200, load_state())
            return
        self._reply(404, {"message": "not found"})

    def do_DELETE(self):
        if not self._authed():
            self._reply(401, {"message": "unauthorized"})
            return
        dev_id = self.path.rstrip("/").split("/")[-1]
        record_delete(dev_id)
        self._reply(204, None)

    def _reply(self, code, obj):
        body = b"" if obj is None else json.dumps(obj).encode()
        self.send_response(code)
        if obj is not None:
            self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)


def main():
    global ARGS
    p = argparse.ArgumentParser()
    p.add_argument("--port", type=int, required=True)
    p.add_argument("--token", default="testkey")
    p.add_argument("--state", required=True)
    p.add_argument("--fail-500", type=int, default=0)
    p.add_argument("--fail-timeout", action="store_true")
    ARGS = p.parse_args()
    srv = ThreadingHTTPServer(("127.0.0.1", ARGS.port), Handler)
    print(f"[mock] listening on 127.0.0.1:{ARGS.port}", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
