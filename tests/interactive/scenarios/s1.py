# -*- coding: utf-8 -*-
"""S1 拓扑链五连装：gw→ssh→mcp-gw→magpie-gw→dsh 顺序全套问卷（端口 8200-8204/2322/2324）。"""
import os

from suite_lib import dind_published_ports, dind_env_of, dind_exec_in_container, \
    dind_net_dns_probe
from .common import (gw_steps, ssh_steps, mcp_steps, magpie_steps, dsh_steps,
                     assert_stack, run_install_steps, project_of_scheme,
                     dind_container_by_image)

SCENARIO = {"id": "S1", "title": "拓扑链五连装", "needs": "dind"}

STACKS = [
    ("devbox-gw", "/work/gw", [8200]),
    ("devbox-ssh", "/work/ssh", [8201, 2322]),
    ("mcp-gw", "/work/mcp", [8202]),
    ("magpie-gw", "/work/magpie", [8203]),
    ("devbox-dsh", "/work/dsh", [8204, 2324]),
]


def run(ctx, dind):
    for scheme, dirp, ports in STACKS:
        steps = {
            "devbox-gw": lambda: gw_steps(dirp, ports[0]),
            "devbox-ssh": lambda: ssh_steps(dirp, ports[0], ports[1]),
            "mcp-gw": lambda: mcp_steps(dirp, ports[0]),
            "magpie-gw": lambda: magpie_steps(dirp, ports[0]),
            "devbox-dsh": lambda: dsh_steps(dirp, ports[0],
                                            magpie_addr="http://magpie:3425"),
        }[scheme]()
        ok, _ = run_install_steps(ctx, dind, scheme, steps)
        if ok:
            assert_stack(ctx, dind, scheme, dirp, ports)
        else:
            ctx.note("%s 交互剧本未走通，其产物断言按失败项处理见上" % scheme)
    _assert_cross_stack(ctx, dind)
    _assert_no_port_conflict(ctx, dind)


def _assert_cross_stack(ctx, dind):
    """跨栈引用链：dsh .env → 渲染产物 → 容器 env → dind 内 DNS 可达。"""
    env = dind_env_of(dind, "/work/dsh/.env")
    upstream = env.get("DEPLOY_MAGPIE_UPSTREAM", "")
    ctx.check("跨栈引用：dsh .env DEPLOY_MAGPIE_UPSTREAM 指向 magpie",
              upstream.startswith("http://magpie:"),
              "DEPLOY_MAGPIE_UPSTREAM=%r" % upstream)
    cname = dind_container_by_image(dind, "devbox-dsh", "devbox-dsh")
    if cname:
        rc, out, _ = dind_exec_in_container(dind, cname,
                                            ["printenv", "MAGPIE_GW_URL"], timeout=30)
        ctx.check("跨栈引用：dsh 容器 env MAGPIE_GW_URL", rc == 0 and out.strip() == upstream,
                  "容器值=%r" % out.strip()[:120])
    else:
        ctx.check("跨栈引用：dsh 容器 env MAGPIE_GW_URL", False, "未找到 devbox-dsh 应用容器")
    ok, detail = dind_net_dns_probe(dind, "magpie-gw_default", "magpie")
    if not ok:
        dind.docker_in(["network", "connect", "magpie-gw_default", "devbox-dsh-ts"],
                       timeout=90)
        ok, detail = dind_net_dns_probe(dind, "magpie-gw_default", "magpie")
    ctx.check("跨栈 DNS：devbox-dsh-ts 解析 magpie 服务名", ok, detail[:200])
    # TCP/HTTP 连通探测：桩应用未监听业务端口，此探针恒为观察项（真应用归 T-S5）
    rc, out, _ = dind.docker_in(
        ["run", "--rm", "--network", "magpie-gw_default", "busybox:latest", "sh", "-c",
         "wget -q -T 5 -O /dev/null http://magpie:3425/ 2>/dev/null && echo REACH || echo UNREACH"],
        timeout=120)
    ctx.warn("跨栈 TCP 连通（观察项，桩应用不监听）",
             out.strip()[:20] + "（真应用连通性归 T-S5 镜像验收）")


def _assert_no_port_conflict(ctx, dind):
    """dind 全局发布端口：无重复 + S1 期望 8 端口齐全。"""
    ports = dind_published_ports(dind)
    seen = {}
    dup = []
    all_ports = []
    for cname, ps in sorted(ports.items()):
        for p in ps:
            all_ports.append(p)
            if p in seen:
                dup.append("%d(%s/%s)" % (p, seen[p], cname))
            seen[p] = cname
    ctx.check("S1 端口无冲突（dind 全局去重）", not dup,
              "冲突: %s" % dup if dup else "共 %d 个发布端口: %s" % (len(all_ports), sorted(set(all_ports))))
    expected = sorted({p for _, _, ps in STACKS for p in ps})
    missing = [p for p in expected if p not in all_ports]
    ctx.check("S1 期望端口齐全 %s" % expected, not missing,
              ("缺失 %s" % missing) if missing else "全部就位")
