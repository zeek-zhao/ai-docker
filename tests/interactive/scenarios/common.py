# -*- coding: utf-8 -*-
"""scenarios — deploy-suite 交互测试场景包（S1~S5）。

每个场景模块暴露：
    SCENARIO = {"id": "S1", "title": "…", "needs": "dind"|"image"|"dind+token", "with_ts": bool}
    run(ctx, dind) — ctx: suite_lib.Ctx；dind: suite_lib.Dind（needs=image 时可为 None）

注册表见 __init__.py；答卷剧本锚点一律取 questions.yaml prompt 前缀 /
契约 §2 行为锚点（逐字），答案顺序 = 问卷出现顺序。
"""

from suite_lib import (  # noqa: F401  再导出给各场景用
    ANCHOR_DONE, ANCHOR_MENU, ANCHOR_UPGRADE, ANCHOR_ROLLBACK,
    anchor_port_conflict, SCHEME_ORDER,
    ScenarioFail, SuiteSession, walk,
    dind_compose_config_ok, dind_compose_cat, dind_env_of, dind_exec_in_container,
    dind_file_nonempty, dind_glob, dind_latest_report, dind_project_of,
    dind_published_ports, dind_read_file, dind_snapshot_dir, dind_wait_stack_healthy,
    dind_net_dns_probe, dind_container_inspect, docker_host,
)
import os
import time

# TS 问项的条件兜底答案：TS=0 流程中该问项被跳过、此值不会被消费；
# 万一被问（异常路径），也是无危害的假 key（真实 authkey 仅 S4 从 ts_token 读取）。
SECRET_DUMMY = "ts3-dummy-not-a-real-key"


# ---------------------------------------------------------------------------
# 答卷剧本构造器（答案顺序与 solutions/<ID>/deploy/questions.yaml 严格一致）
# ---------------------------------------------------------------------------

def gw_steps(deploy_dir, web_port, ts="0"):
    """devbox-gw：①目录②Web 入口端口③启用 TS④authkey(密)⑤节点名⑥TS serve⑦模式⑧上游容器⑨镜像 tag。

    ts=0 时④⑤⑥被 derive.sh 钩子跳过（optional 步骤 6s 内自动略过）。
    """
    return [
        {"anchor": "部署目录", "send": deploy_dir, "desc": "DEPLOY_DIR"},
        {"anchor": "Web 入口端口", "send": str(web_port), "desc": "DEPLOY_WEB_PORT"},
        {"anchor": "启用 Tailscale", "send": ts, "desc": "DEPLOY_ENABLE_TAILSCALE"},
        {"anchor": "Tailscale auth key", "send": SECRET_DUMMY, "optional": True},
        {"anchor": "TS 网内主机名", "send": "", "optional": True},
        {"anchor": "启用 TS serve", "send": "", "optional": True},
        {"anchor": "部署模式", "send": "standalone", "desc": "独立栈（端口可发布）"},
        # 网关上游二选一：仅当 dind 内 devbox-ssh 与 devbox-dsh 同时在役才出现（全矩阵实录）；
        # 回答后套件不再问「上游主容器名」，故后者也设 optional——两种流程都兼容
        {"anchor": "devbox-dsh/devbox-ssh", "send": "devbox-dsh", "optional": True,
         "desc": "网关上游二选一（ssh+dsh 同在役才出现）"},
        {"anchor": "上游主容器名", "send": "", "optional": True},
        {"anchor": "镜像 tag", "send": ""},
        {"anchor": "镜像拉取源", "send": "", "desc": "DEPLOY_IMAGE_MIRROR（回车=ghcr 官方直连）"},
        {"anchor": ANCHOR_DONE, "timeout": 900, "desc": "部署完成锚点（含 reports/ 产物行）"},
    ]


def ssh_steps(deploy_dir, web_port, ssh_port, ts="0"):
    """devbox-ssh：①目录②Web 页面端口③SSH 宿主端口④镜像 tag⑤VPN⑥TLS⑦TS⑧authkey(密,条件)⑨管理员密码(auto)。"""
    return [
        {"anchor": "部署目录", "send": deploy_dir},
        {"anchor": "Web 页面端口", "send": str(web_port)},
        {"anchor": "SSH 宿主端口", "send": str(ssh_port)},
        {"anchor": "镜像 tag", "send": ""},
        {"anchor": "镜像拉取源", "send": "", "desc": "DEPLOY_IMAGE_MIRROR（回车=ghcr 官方直连）"},
        {"anchor": "启用 VPN", "send": "0"},
        {"anchor": "启用 TLS", "send": ""},
        {"anchor": "启用 Tailscale", "send": ts},
        {"anchor": "Tailscale auth key", "send": SECRET_DUMMY, "optional": True},
        {"anchor": "管理员密码", "send": "", "desc": "回车=自动生成"},
        {"anchor": ANCHOR_DONE, "timeout": 900},
    ]


def mcp_steps(deploy_dir, listen_port):
    """mcp-gw：①目录②监听端口③镜像 tag(final)④第一步·类型多选⑤②每类型实例数⑥③端口+凭证。

    凭证 prompt 前缀来自 questions.yaml（第三步·<t> 实例<n> <cprompt>（必填无默认））。
    """
    return [
        {"anchor": "部署目录", "send": deploy_dir},
        {"anchor": "网关宿主监听端口", "send": str(listen_port)},
        {"anchor": "镜像 tag", "send": ""},
        {"anchor": "镜像拉取源", "send": "", "desc": "DEPLOY_IMAGE_MIRROR（回车=ghcr 官方直连）"},
        {"anchor": "第一步·", "send": "gerrit,github", "desc": "类型多选"},
        {"anchor": "第二步·gerrit", "send": ""},
        {"anchor": "第三步·gerrit 实例1 端口", "send": ""},
        {"anchor": "第三步·gerrit 实例1 Gerrit 站点地址", "send": "https://gerrit.example.com"},
        {"anchor": "第三步·gerrit 实例1 Gerrit 用户名", "send": "ts3-bot"},
        {"anchor": "第三步·gerrit 实例1 Gerrit HTTP 密码", "send": "ts3-gerrit-secret-stub"},
        {"anchor": "第二步·github", "send": ""},
        {"anchor": "第三步·github 实例1 端口", "send": ""},
        {"anchor": "第三步·github 实例1 GitHub API 地址", "send": "https://api.github.com"},
        {"anchor": "第三步·github 实例1 GitHub PAT", "send": "ts3-github-pat-stub"},
        {"anchor": ANCHOR_DONE, "timeout": 900},
    ]


def magpie_steps(deploy_dir, gw_port, ts="0"):
    """magpie-gw：①目录②网关 TS③authkey(密,条件)④网关镜像⑤宿主发布端口⑥⑦⑧三个 key(auto)⑨备份仓⑩镜像 tag。"""
    return [
        {"anchor": "部署目录", "send": deploy_dir},
        {"anchor": "网关启用 Tailscale", "send": ts},
        {"anchor": "Tailscale auth key", "send": SECRET_DUMMY, "optional": True},
        {"anchor": "网关镜像", "send": ""},
        {"anchor": "宿主发布端口", "send": str(gw_port)},
        {"anchor": "面板登录 key", "send": "", "desc": "回车=自动生成"},
        {"anchor": "网关部署用 caller key", "send": ""},
        {"anchor": "/help 帮助页密码", "send": ""},
        {"anchor": "备份仓", "send": ""},
        {"anchor": "镜像 tag", "send": ""},
        {"anchor": "镜像拉取源", "send": "", "desc": "DEPLOY_IMAGE_MIRROR（回车=ghcr 官方直连）"},
        {"anchor": ANCHOR_DONE, "timeout": 900},
    ]


def dsh_steps(deploy_dir, web_port, magpie_addr="", authkey=None, port2=None):
    """devbox-dsh：①目录②Web 页面端口③Magpie 网关地址④启用 DSH 面板⑤镜像 tag。

    authkey 给值则等待 authkey 问项（S4）；None 则 optional 略过（S1，TS 认证由镜像内消费）。
    port2 给值则额外应答第二端口问项（升级版问卷兼容位，缺省不出现）。
    """
    steps = [
        {"anchor": "部署目录", "send": deploy_dir},
        {"anchor": "Web 页面端口", "send": str(web_port)},
    ]
    if port2 is not None:
        steps.append({"anchor": "SSH 宿主端口", "send": str(port2), "optional": True})
    steps += [
        {"anchor": "Magpie 网关地址", "send": magpie_addr},
        {"anchor": "启用 DSH", "send": "1"},
        {"anchor": "镜像 tag", "send": ""},
        {"anchor": "镜像拉取源", "send": "", "desc": "DEPLOY_IMAGE_MIRROR（回车=ghcr 官方直连）"},
    ]
    if authkey:
        steps.append({"anchor": "Tailscale auth key", "send": authkey, "optional": True})
    else:
        steps.append({"anchor": "Tailscale auth key", "send": SECRET_DUMMY,
                      "optional": True})
    steps.append({"anchor": ANCHOR_DONE, "timeout": 900})
    return steps


# ---------------------------------------------------------------------------
# 栈断言助手
# ---------------------------------------------------------------------------

def project_of_scheme(scheme):
    return "ai-docker" if scheme == "mcp-gw" else scheme


def dind_container_by_image(dind, project, image_kw):
    """按 compose 项目 label + 镜像名关键字定位容器名。"""
    rc, out, _ = dind.docker_in(
        ["ps", "-a", "--format", "{{.Names}}\\t{{.Image}}",
         "--filter", "label=com.docker.compose.project=%s" % project], timeout=60)
    for line in out.splitlines():
        name, _, img = line.partition("\t")
        if image_kw in img:
            return name
    return ""


def dind_project_published_ports(dind, project):
    ports = dind_published_ports(dind)
    got = []
    for cname, plist in ports.items():
        proj = dind_project_of(dind, cname)
        if proj == project:
            got += plist
    return sorted(got)


def assert_stack(ctx, dind, scheme, deploy_dir, expected_ports, tag=""):
    """通用栈产物断言：compose config / .env / 容器 Up+healthy / 发布端口 / 部署报告。

    健康判定说明：dind 内应用镜像为 busybox 桩（见 README「桩镜像」），
    healthcheck 探针命令为模板原文、由桩内 fake curl/wget/tailscale 应答 ——
    即「健康检查链路真实执行、应用内容为桩」，真应用质量归 T-S5 镜像验收。
    """
    pfx = "%s%s" % (scheme, ("(%s)" % tag) if tag else "")
    project = project_of_scheme(scheme)
    ok, detail = dind_compose_config_ok(dind, project, deploy_dir)
    ctx.check("%s compose config 校验" % pfx, ok,
              detail or ("docker compose -p %s -f %s/compose.yml config -q 通过" %
                         (project, deploy_dir)))
    env = dind_env_of(dind, os.path.join(deploy_dir, ".env"))
    ctx.check("%s .env 存在且非空" % pfx, bool(env), "%d 个变量" % len(env))
    all_run, all_healthy, rows = dind_wait_stack_healthy(dind, project, timeout=200)
    names = [(r.split("\t")[0], r.split("\t")[1]) for r in rows]
    ctx.check("%s 容器全部 Up" % pfx, all_run,
              "; ".join("%s %s" % (n, s.split(",")[0]) for n, s in names)[:240])
    ctx.check("%s 容器全部 healthy" % pfx, all_healthy,
              ("healthcheck 全绿（探针=模板原文/桩应答）" if all_healthy
               else "; ".join("%s %s" % (n, s) for n, s in names)[:300]))
    got = dind_project_published_ports(dind, project)
    exp = sorted(expected_ports)
    # 子集断言：模板可能附带计划外辅端口（如 gw 的 22→临时端口）；期望端口必须全部在位
    ctx.check("%s 宿主发布端口含%s" % (pfx, exp), all(p in got for p in exp),
              "期望 %s ⊆ 实际 %s" % (exp, got))
    rep = []
    for _ in range(15):  # 报告渲染在摘要横幅前一瞬，留重试窗防竞速
        rep = dind_glob(dind, os.path.join(deploy_dir, "reports", "*.md"))
        if rep:
            break
        time.sleep(2)
    ctx.check("%s 部署报告生成" % pfx, bool(rep),
              os.path.basename(rep[-1]) if rep else "reports/ 无文件")
    return project, env


def run_install_steps(ctx, dind, scheme, steps, tag="", network=None, extra_args=None,
                      with_token=False, extra_env=None):
    """拉起一次套件交互并按剧本走完。返回 (ok, sess)。

    ScenarioFail 已捕获并记为断言失败（截屏路径入 detail），不再向上抛。
    """
    sess = SuiteSession(ctx, dind, scheme=scheme, network=network,
                        extra_args=extra_args, with_token=with_token,
                        name_suffix=tag, extra_env=extra_env)
    ok = True
    try:
        sess.spawn()
        walk(ctx, sess, steps, label="%s%s" % (scheme, tag))
    except ScenarioFail as e:
        ctx.check("%s%s 交互剧本" % (scheme, tag), False, str(e))
        ok = False
    finally:
        sess.close()
    return ok, sess
