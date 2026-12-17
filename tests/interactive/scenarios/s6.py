# -*- coding: utf-8 -*-
"""S6 devbox-gw 模式默认回归（v28-P0″ 复现固化）：A 幻影上游拦截 / B 默认 standalone 全装。

A 负例复现（env 驱动，与需求方实测口径一致）：env 注入 DEPLOY_MODE=sidecar +
  DEPLOY_UPSTREAM_CONTAINER=devbox（幻影名）→ 问卷整段跳过 → 渲染前校验
  ins_pre_render_check 拦截，契约锚点 `不在役`（附在役容器清单）→ 断言 compose.yml
  未落盘、无容器创建。v28 修复前该输入渲染 `network_mode: "container:devbox"`，
  compose up 即 "No such container: devbox"（需求方实测二连败第二发）。
B 默认路径：问卷交互（部署模式回车=standalone 默认，上游容器名问项被 ins_ask_skip
  跳过；决议 C 动态问项 ssh+dsh 同在役时在场，optional 兼容）→ 全栈安装断言 +
  渲染产物断言（无 network_mode / ports 发布 / container_name 显式固定 /
  .env DEPLOY_MODE=standalone / DEPLOY_UPSTREAM_CONTAINER 空或动态问项在役真名）。

同方案多栈共存口径：compose 项目名=方案名（project_of_scheme），S1/S3 遗留 gw 栈与本场景
同 project —— B 部署前 compose down 清场，避免旧渲染产物干扰断言。
"""
from suite_lib import (ANCHOR_DONE, SuiteSession, dind_compose_cat, dind_env_of,
                       walk)
from .common import assert_stack, project_of_scheme, run_install_steps

SCENARIO = {"id": "S6", "title": "gw 模式默认回归（幻影上游拦截+默认 standalone）", "needs": "dind",
            # 全桩路径：模式语义/问卷/渲染产物校验与镜像内容无关（同 S1/S2 桩口径）
            "ensure": []}

DIR_NEG = "/work/gw-s6n"
DIR_OK = "/work/gw-s6"
PORT_NEG = 8304
PORT_OK = 8305


def _steps(dirp, port):
    """devbox-gw 问卷骨架（B 默认路径；TS=0：authkey/节点名/serve 被钩子跳过）。"""
    return [
        {"anchor": "部署目录", "send": dirp, "desc": "DEPLOY_DIR"},
        {"anchor": "Web 入口端口", "send": str(port), "desc": "DEPLOY_WEB_PORT"},
        {"anchor": "启用 Tailscale", "send": "0", "desc": "TS=0（dind 无 tailnet）"},
        {"anchor": "Tailscale auth key", "send": "", "optional": True},
        {"anchor": "TS 网内主机名", "send": "", "optional": True},
        {"anchor": "启用 TS serve", "send": "", "optional": True},
        {"anchor": "部署模式", "send": "", "desc": "回车=默认 standalone（v28-P0″ 修正点）"},
        {"anchor": "devbox-dsh/devbox-ssh", "send": "devbox-dsh", "optional": True,
         "desc": "决议 C 动态问项（ssh+dsh 同在役才出现；standalone 下答在役真名，空值无效会重问）"},
        {"anchor": "上游主容器名", "send": "", "optional": True,
         "desc": "standalone（默认）下问项被 ins_ask_skip 跳过"},
        {"anchor": "镜像 tag", "send": ""},
        {"anchor": "镜像拉取源", "send": "", "desc": "DEPLOY_IMAGE_MIRROR（回车=ghcr 官方直连）"},
    ]


def _first(text, kw):
    for ln in text.splitlines():
        if kw in ln:
            return ln.strip()[:100]
    return ""


def _teardown_legacy(ctx, dind):
    """S1/S3 同 project（devbox-gw）遗留栈下线 + 残留 devbox-gw 容器兜底清理。"""
    for f in ("/work/gw/compose.yml", "/work/gw-s3/compose.yml", "/work/gw-s6/compose.yml"):
        dind.docker_in(["compose", "-p", project_of_scheme("devbox-gw"),
                        "-f", f, "down", "--remove-orphans"], timeout=120)
    dind.docker_in(["rm", "-f", "devbox-gw"], timeout=60)


def run(ctx, dind):
    _teardown_legacy(ctx, dind)

    # ---- A 负例：sidecar + 幻影上游 devbox → 渲染前校验拦截 ----
    # env 驱动复现（与需求方实测口径一致：非交互 env 注入）：全变量给值 → 问卷整段
    # 跳过（含决议 C 动态问项，避免全矩阵在役状态影响）→ 直达渲染前校验 → ins_die。
    ctx.note("A：复现 v28-P0″（env 注入 sidecar + 幻影上游 devbox）→ 期待渲染前拦截")
    sess = SuiteSession(ctx, dind, scheme="devbox-gw", name_suffix="-s6neg",
                        extra_env={"DEPLOY_DIR": DIR_NEG, "DEPLOY_WEB_PORT": str(PORT_NEG),
                                   "DEPLOY_ENABLE_TAILSCALE": "0",
                                   "DEPLOY_MODE": "sidecar",
                                   "DEPLOY_UPSTREAM_CONTAINER": "devbox",
                                   "DEPLOY_IMAGE_TAG": "latest"})
    try:
        sess.spawn()
        walk(ctx, sess, [{"anchor": "镜像拉取源", "send": "",
                          "desc": "空串 env 不视作已提供（镜像拉取源仍提问；回车=ghcr 直连）"},
                         {"anchor": "不在役",
                          "desc": "契约锚点：ins_pre_render_check 拦截文案（含在役容器清单）"}],
             label="devbox-gw-s6neg")
        ctx.check("A：幻影上游被渲染前拦截（ins_die 锚点）", True, "锚点『不在役』命中")
    except Exception as e:  # ScenarioFail/锚点 miss
        ctx.check("A：幻影上游被渲染前拦截（ins_die 锚点）", False, str(e)[:240])
    finally:
        sess.close()
    rc, out, _ = dind.docker_in(["ls", "%s/compose.yml" % DIR_NEG], timeout=30)
    ctx.check("A：compose.yml 未落盘（拦截先于渲染）", rc != 0, (out or "").strip()[:120])
    rc, out, _ = dind.docker_in(
        ["ps", "-a", "--format", "{{.Names}}", "--filter", "name=devbox-gw"],
        timeout=30)
    ctx.check("A：无容器被创建（不再 No such container 静默炸栈）", "devbox-gw" not in out,
              out.strip()[:120] or "无 devbox-gw 容器")

    # ---- B 默认路径：部署模式回车（默认 standalone）→ 全装全绿 ----
    ctx.note("B：默认路径（部署模式回车=standalone，上游问项跳过）→ 全栈安装")
    ok, _ = run_install_steps(ctx, dind, "devbox-gw",
                              _steps(DIR_OK, PORT_OK)
                              + [{"anchor": ANCHOR_DONE, "timeout": 900}],
                              tag="-s6ok")
    if not ok:
        return
    assert_stack(ctx, dind, "devbox-gw", DIR_OK, [PORT_OK], tag="s6默认standalone")
    env = dind_env_of(dind, DIR_OK + "/.env")
    ctx.check("B：.env DEPLOY_MODE=standalone（问卷默认）",
              env.get("DEPLOY_MODE") == "standalone",
              "DEPLOY_MODE=%r" % env.get("DEPLOY_MODE"))
    up = env.get("DEPLOY_UPSTREAM_CONTAINER", "")
    if up == "":
        ctx.check("B：.env DEPLOY_UPSTREAM_CONTAINER 空（幻影默认已取消）", True, "空值（standalone 无上游语义）")
    elif up in ("devbox-dsh", "devbox-ssh"):
        ctx.check("B：.env DEPLOY_UPSTREAM_CONTAINER 空（幻影默认已取消）", True,
                  "决议 C 在役检测态默认 %s（单在役候选自动取真名，非幻影）" % up)
    else:
        ctx.check("B：.env DEPLOY_UPSTREAM_CONTAINER 空（幻影默认已取消）", False,
                  "DEPLOY_UPSTREAM_CONTAINER=%r（既非空也非动态问项合法值）" % up)
    compose = dind_compose_cat(dind, DIR_OK)
    ctx.check("B：渲染产物无 network_mode（不再挂接幻影上游）",
              "network_mode" not in compose,
              ("含 %s" % _first(compose, "network_mode"))
              if "network_mode" in compose else "无 network_mode")
    ctx.check("B：渲染产物 ports 发布 %d" % PORT_OK,
              ("%d:%d" % (PORT_OK, PORT_OK)) in compose,
              "期望 %d:%d 在 ports 段" % (PORT_OK, PORT_OK))
    ctx.check("B：渲染产物 container_name 显式 devbox-gw",
              "container_name: devbox-gw" in compose, "v24 SV-1 决议 C")
    exp_net = ("%s-gw-net" % up) if up else "devbox-gw-net"
    ctx.check("B：渲染产物 GW-4 网络名 %s（空上游回退稳定名，不渲染非法空名）" % exp_net,
              "name: %s" % exp_net in compose, "GW-4 + v28-P0″ 网络自动编排")
