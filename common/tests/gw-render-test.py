#!/usr/bin/env python3
# =============================================================================
# gw-render-test.py —— gw-render.sh 渲染契约等价断言（bats 缺失环境兜底，v23 GW-1）
# 与 common/tests/gw-render.bats 用例①-⑨一一对应；全过 exit 0，任一失败 exit 1。
# 用法：python3 common/tests/gw-render-test.py（离线；无网络/docker 依赖；
#       GW_VALIDATE=0 跳过 caddy validate）。依赖：python3 + PyYAML。
# =============================================================================
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
RENDER = os.path.join(HERE, "..", "deploy", "gw-render.sh")
FIX = os.path.join(HERE, "fixtures", "gw-render")
TMP = tempfile.mkdtemp(prefix="gw-render-test-")

fails = []
_seq = [0]


def check(cond, msg):
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        fails.append(msg)


def run_render(env_extra, fixture="proxies.yaml"):
    _seq[0] += 1
    env = {"PATH": os.environ.get("PATH", ""), "HOME": os.environ.get("HOME", TMP)}
    env.update(env_extra)
    env["GW_VALIDATE"] = "0"
    out = os.path.join(TMP, "out-%d" % _seq[0])
    p = subprocess.run(
        ["bash", RENDER, "--proxies", os.path.join(FIX, fixture), "--out", out],
        env=env, capture_output=True, text=True,
    )
    return p, out


def rd(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


FULL = {"LAN_IP": "192.168.1.10", "TS_IP": "100.100.2.5", "TS_NAME": "devbox-gw",
        "WEB_PORT": "8000", "ENABLE_TAILSCALE": "1", "ENABLE_FILES": "1",
        "ENABLE_DSH": "1", "ENABLE_MAGPIE": "1", "ENABLE_MCPGW": "1"}

# ① 全开渲染：三组站点块 + 18 handle_path
p, out = run_render(dict(FULL))
t = rd(out) if p.returncode == 0 else ""
check(p.returncode == 0, "① 全开渲染退出码 0")
check("https://192.168.1.10:8000 {" in t, "① LAN 组站点块")
check("https://100.100.2.5:8000 {" in t, "① TS IP 组站点块")
check("https://devbox-gw:8000 {" in t, "① TS 短域名组站点块")
check(t.count("https://") >= 0 and sum(1 for ln in t.splitlines() if ln.startswith("https://")) == 3,
      "① 站点块恰 3 组")
check(t.count("handle_path /proxies/") == 18, "① handle_path 恰 18 个（6 条目×3 组）")
check(t.count("reverse_proxy 127.0.0.1:7681") == 3, "① ttyd 反代 7681 每组一处")
check("admin localhost:2019" in t, "① admin 回环端点（reload 生效链依赖）")

# ② 关 ENABLE_MCPGW
env = dict(FULL, ENABLE_MCPGW="0")
p, out = run_render(env)
t = rd(out) if p.returncode == 0 else ""
check(p.returncode == 0, "② 关 MCPGW 退出码 0")
check("mcp-gw" not in t, "② mcp-gw 条目消失")
check(t.count("handle_path /proxies/") == 15, "② 剩 5 条目×3 组")
check(t.count("reverse_proxy 127.0.0.1:3430") == 3, "② magpie 未受影响")

# ③ files 端口=8081
p, out = run_render(dict(FULL))
t = rd(out) if p.returncode == 0 else ""
check(t.count("reverse_proxy 127.0.0.1:8081") == 3, "③ files 反代 8081 每组一处")
check(any(ln.strip().startswith("handle_path /proxies/files/*")
          and rd(out).splitlines()[i + 1].strip() == "reverse_proxy 127.0.0.1:8081"
          for i, ln in enumerate(t.splitlines())), "③ files 块内相邻反代行")

# ④ dsh https 上游
p, out = run_render(dict(FULL))
t = rd(out) if p.returncode == 0 else ""
check(t.count("tls_insecure_skip_verify") == 3, "④ https transport 跳过校验每组一处")
lines = t.splitlines()
check(any(ln.strip().startswith("handle_path /proxies/dsh/*")
          and lines[i + 1].strip() == "reverse_proxy https://127.0.0.1:8000 {"
          for i, ln in enumerate(lines)), "④ dsh 反代 https://127.0.0.1:8000")

# ⑤ skip 注记 + gated 夹具单开 files
env = {"LAN_IP": "192.168.1.10", "TS_IP": "100.100.2.5", "TS_NAME": "devbox-gw",
       "WEB_PORT": "8000", "ENABLE_TAILSCALE": "0", "ENABLE_FILES": "1",
       "ENABLE_DSH": "0", "ENABLE_MAGPIE": "0", "ENABLE_MCPGW": "0"}
p, out = run_render(env, fixture="proxies-gated.yaml")
t = rd(out) if p.returncode == 0 else ""
check(p.returncode == 0, "⑤ gated 开 files 退出码 0")
check(t.count("handle_path /proxies/files/") == 1, "⑤ 仅 files 渲染（TS=0 仅 LAN 组）")
check("skipme" not in t, "⑤ skip 注记条目恒不渲染")
check(t.count("handle_path /proxies/") == 1, "⑤ handle_path 恰 1 个")

# ⑥ ENABLE_TAILSCALE=0 整组不渲染
env = dict(FULL, ENABLE_TAILSCALE="0")
p, out = run_render(env)
t = rd(out) if p.returncode == 0 else ""
check(p.returncode == 0, "⑥ TS=0 退出码 0")
check(sum(1 for ln in t.splitlines() if ln.startswith("https://")) == 1, "⑥ 仅 LAN 站点组")
check("100.100.2.5" not in t, "⑥ TS IP 未出现")
# GW-6（a25a104）起 default_sni 恒渲染（IP 字面量 URL 不发 SNI，需固定兜底名命中
# 证书池；取值回退序 GW_DEFAULT_SNI→TS_NAME→LAN_IP），TS=0 时短域名仅存在于
# default_sni 兜底行，不得出现 TS 站点组（ts-serve/短域名路由）——与
# gw-render.bats ⑥ 断言（2a9669c）逐字对齐。
check(t.count("devbox-gw") == 1, "⑥ 短域名仅 default_sni 兜底行一处")
check("default_sni devbox-gw" in t, "⑥ default_sni 恒渲染兜底行在位")

# ⑦ 退出码语义
p, _ = run_render({"TS_IP": "100.100.2.5"})
check(p.returncode == 2, "⑦a LAN_IP 缺失 → 2")
p, _ = run_render({"LAN_IP": "192.168.1.10"}, fixture="nope.yaml")
check(p.returncode == 2, "⑦b proxies 缺失 → 2")
p, _ = run_render({"LAN_IP": "192.168.1.10", "ENABLE_TAILSCALE": "1",
                   "TS_IP": "", "ENABLE_FILES": "0", "ENABLE_DSH": "0",
                   "ENABLE_MAGPIE": "0", "ENABLE_MCPGW": "0"})
check(p.returncode == 2, "⑦c TS=1 无 TS_IP → 2")
p, out = run_render({"LAN_IP": "192.168.1.10", "TS_IP": "100.100.2.5", "TS_NAME": "devbox-gw",
                     "WEB_PORT": "8000", "ENABLE_TAILSCALE": "0", "ENABLE_FILES": "0",
                     "ENABLE_DSH": "0", "ENABLE_MAGPIE": "0", "ENABLE_MCPGW": "0"},
                    fixture="proxies-gated.yaml")
check(p.returncode == 3, "⑦d 全条目关闭 → 3")
t = rd(out) if os.path.exists(out) else ""
check("respond 404" in t and "https://192.168.1.10:8000 {" in t, "⑦d 最小 Caddyfile 已写")
check("handle_path" not in t, "⑦d 最小配置无代理块")
check("警告" in (p.stderr or ""), "⑦d stderr 渲染空告警")

# ⑧ 脚本 bash -n + 夹具 YAML 可解析
for s in ("gw-render.sh", "gw-reload.sh", "gw-caddy.sh"):
    p = subprocess.run(["bash", "-n", os.path.join(HERE, "..", "deploy", s)], capture_output=True)
    check(p.returncode == 0, "⑧ bash -n %s" % s)
try:
    import yaml
    a = yaml.safe_load(open(os.path.join(FIX, "proxies.yaml"), encoding="utf-8"))["proxies"]
    g = yaml.safe_load(open(os.path.join(FIX, "proxies-gated.yaml"), encoding="utf-8"))["proxies"]
    ok = len(a) == 6 and len(g) == 5 and a[2]["port"] == 8081 \
        and a[2]["feature"] == "ENABLE_FILES" and a[3]["scheme"] == "https" \
        and g[-1].get("skip") is True
    check(ok, "⑧ 夹具 YAML 可解析且条目数/键值合规")
except Exception as e:  # noqa: BLE001
    check(False, "⑧ 夹具 YAML 解析异常：%s" % e)

# ⑨ /selftest 自检状态页路由（v24 SV-2 · 决议 B）：三站点块各一处 + 最小配置保留
p, out = run_render(dict(FULL))
check(p.returncode == 0, "⑨ 全开渲染退出码 0")
t = rd(out) if p.returncode == 0 else ""
check(t.count("handle /selftest/*") == 3, "⑨ 三站点块各一处 handle /selftest（6 条目×3 组之外）")
check(t.count("redir /selftest /selftest/ 308") == 3, "⑨ 无斜杠 308 跳转每组一处")
check("root /opt/devbox/gw/selftest" in t, "⑨ file_server root 指向挂载点")
check("index index.html" in t, "⑨ file_server index=index.html")
first_selftest = next((i for i, ln in enumerate(t.splitlines()) if "handle /selftest/" in ln), -1)
first_handle_path = next((i for i, ln in enumerate(t.splitlines()) if "handle_path /proxies/" in ln), -1)
check(0 <= first_selftest < first_handle_path, "⑨ /selftest 在 proxies 之前接线（路由优先）")
p, out = run_render({"LAN_IP": "192.168.1.10", "WEB_PORT": "8000", "ENABLE_TAILSCALE": "0",
                     "ENABLE_FILES": "0", "ENABLE_DSH": "0", "ENABLE_MAGPIE": "0",
                     "ENABLE_MCPGW": "0"}, fixture="proxies-gated.yaml")
check(p.returncode == 3, "⑨ TS=0 最小配置退出码 3")
t = rd(out) if os.path.exists(out) else ""
check("handle /selftest/*" in t, "⑨ 最小配置保留 /selftest 路由")
check("handle_path" not in t, "⑨ 最小配置仍无代理块")

print()
if fails:
    print("共 %d 项失败：" % len(fails))
    for m in fails:
        print("  FAIL " + m)
    sys.exit(1)
print("gw-render-test.py 全部通过")
