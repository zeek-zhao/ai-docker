# -*- coding: utf-8 -*-
"""S4 TS 集成（真实 tailnet 操作，默认 SKIP，--with-ts 启用）。

流程：真 tailscale 镜像入 dind → ts_token 注入套件容器 → TS_AUTHKEY 从文件读值 sendline
→ devbox-dsh 部署（tailscale sidecar healthcheck 为真探针）→ tailscale status 节点在线
→ TS_API_KEY 编程删除离线旧节点 devbox-dsh(100.85.128.71)（真实 tailnet 操作，
成功或「节点不存在」均算过，如实记录）→ 收尾删除本次 dind 加入的节点（礼貌清理）。
"""
import json
import os
import urllib.error
import urllib.request

from suite_lib import TS_TOKEN_HOST, TS_TOKEN_DIND, dind_wait_stack_healthy, \
    dind_exec_in_container
from .common import dsh_steps, run_install_steps

SCENARIO = {"id": "S4", "title": "TS 集成（真实 tailnet）", "needs": "dind", "with_ts": True}

# TS 镜像 ref 运行时按 questions.yaml image_repo 派生（见 suite_lib._ghcr_ns）
TS_IMAGE = None  # run() 内赋值：dind._ghcr_ns() + "/tailscale:latest"
OLD_NODE_IP = "100.85.128.71"
OLD_NODE_NAME = "devbox-dsh"
DIRP = "/work/dsh-s4"
PORT = 8212
TS_CONTAINER = "devbox-dsh-ts"


def run(ctx, dind):
    if not ctx.with_ts:
        ctx.skip_scenario("--with-ts 未开启（涉及真实 tailnet，缺省 SKIP）；执行请加 --with-ts")
        return
    if not dind.token_mounted:
        ctx.skip_scenario("宿主缺少 %s，无法注入 ts_token" % TS_TOKEN_HOST)
        return
    # 真 tailscale 镜像替换桩（ref 运行时按 image_repo 派生）
    ts_image = dind._ghcr_ns() + "/tailscale:latest"
    dind.docker_in(["rmi", "-f", ts_image], timeout=120)
    # 首选宿主注入（save|load，秒级且不受 dind registry 封锁影响）；无宿主镜像再真拉
    if dind.seed_from_host(ts_image):
        ctx.note("真 tailscale 镜像已自宿主注入：%s" % ts_image)
    else:
        rc, out, err = dind.docker_in(["pull", ts_image], timeout=600)
        if rc != 0:
            ctx.skip_scenario("真 tailscale 镜像获取失败（宿主无镜像且 dind 拉取不可达）：%s" %
                              ((err or out).strip()[:200]))
            return
    # TS_AUTHKEY 从挂载文件读值
    rc, tok, _ = dind.sh("grep '^TS_AUTHKEY=' %s | cut -d= -f2-" % TS_TOKEN_DIND,
                         timeout=30)
    authkey = tok.strip()
    ctx.check("ts_token 含 TS_AUTHKEY 键", rc == 0 and bool(authkey),
              "长度=%d" % len(authkey))
    if not authkey:
        ctx.check("S4 前置条件", False, "无 TS_AUTHKEY，无法完成真实入网")
        return

    steps = dsh_steps(DIRP, PORT, authkey=authkey)
    # 契约偏差（v27 实测，记入报告）：dsh 问卷（questions.yaml）仅 5 问项，**无
    # Tailscale authkey 问项**——authkey 走 DEPLOY_TS_AUTHKEY 环境变量注入
    # （installer GW-4：secret 不落渲染产物）。剧本中的 authkey optional 步保留，
    # 实跑按「问项未出现」跳过并记录。
    ok, _ = run_install_steps(ctx, dind, "devbox-dsh", steps, tag="-s4", with_token=True,
                              extra_env={"DEPLOY_TS_AUTHKEY": authkey})
    if not ok:
        return
    all_run, all_healthy, rows = dind_wait_stack_healthy(dind, "devbox-dsh", timeout=300)
    ctx.check("dsh 栈全部 Up+healthy（tailscale healthcheck 为真探针）",
              all_run and all_healthy,
              "; ".join(r.split("\t")[0] + " " + r.split("\t")[1].split(",")[0]
                        for r in rows)[:240])
    rc, out, err = dind_exec_in_container(
        dind, TS_CONTAINER, ["tailscale", "status", "--peers=false"], timeout=60)
    online = rc == 0 and ("online" in out or "100." in out)
    ctx.check("tailscale status：节点在线（dind 内实测）", online,
              (out or err).strip()[:200])
    dind_ips, dind_name = _self_node(dind)
    # 契约要求：TS_API_KEY 删除离线旧节点（真实 tailnet 操作）
    _ts_delete(ctx, dind, OLD_NODE_IP, OLD_NODE_NAME, mandatory=True)
    # 礼貌清理：本次 dind 加入的节点用后即删（观察项）
    if dind_ips:
        _ts_delete(ctx, dind, dind_ips[0], dind_name or "dind-joined-node",
                   mandatory=False, cleanup=True)


def _self_node(dind):
    rc, js, _ = dind_exec_in_container(
        dind, TS_CONTAINER, ["tailscale", "status", "--json"], timeout=60)
    if rc == 0:
        try:
            data = json.loads(js)
            selfinfo = data.get("Self", {}) or {}
            return list(selfinfo.get("TailscaleIPs") or []), \
                (selfinfo.get("HostName") or "").strip()
        except Exception:
            pass
    return [], ""


def _ts_api(ctx, dind, method, path):
    rc, key, _ = dind.sh(
        "grep '^TS_API_KEY=' %s | cut -d= -f2-" % TS_TOKEN_DIND, timeout=30)
    key = key.strip()
    if not key:
        return None, "ts_token 中无 TS_API_KEY 键"
    req = urllib.request.Request("https://api.tailscale.com" + path, method=method)
    req.add_header("Authorization", "Bearer " + key)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, resp.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return None, "%s: %s" % (type(e).__name__, e)


def _ts_delete(ctx, dind, ip, name_hint, mandatory, cleanup=False):
    label = ("清理本次 dind 节点 %s(%s)" % (name_hint, ip)) if cleanup \
        else "TS_API_KEY 删除离线旧节点 %s(%s)" % (name_hint, ip)
    st, body = _ts_api(ctx, dind, "GET", "/api/v2/tailnet/-/devices")
    if st != 200:
        ctx.check(label, (not mandatory),
                  "设备列表 API 失败 status=%s body=%s" % (st, str(body)[:200]))
        return
    dev_id = ""
    try:
        for dev in json.loads(body).get("devices", []):
            if ip in (dev.get("addresses") or []) or \
                    (dev.get("hostname") or "").lower() == name_hint.lower():
                dev_id = dev.get("id") or ""
                break
    except Exception as e:
        ctx.check(label, (not mandatory), "设备列表解析失败: %s" % e)
        return
    if not dev_id:
        ctx.check(label, True, "节点不存在（契约允许视为通过）")
        return
    st, body = _ts_api(ctx, dind, "DELETE", "/api/v2/device/" + dev_id)
    if st in (200, 204):
        ctx.check(label, True, "已删除（device id=%s，HTTP %s）" % (dev_id, st))
    elif st == 404:
        ctx.check(label, True, "节点不存在（删除时 404）")
    else:
        ctx.check(label, (not mandatory),
                  "删除失败 status=%s body=%s" % (st, str(body)[:200]))
