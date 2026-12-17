# -*- coding: utf-8 -*-
"""S2 端口冲突：dind 内 dummy 占 8202 → 装 mcp-gw 填 8202 → 契约锚点 `端口 8202 已被占用` → 改答 8205。

套件容器以 --network host 运行（与 dind 共 netns），使安装器的
ss -tln / /dev/tcp 双口径探测都能看见占位容器的发布端口。
"""
from suite_lib import anchor_port_conflict, ANCHOR_DONE, dind_env_of, dind_file_nonempty
from .common import assert_stack, run_install_steps

SCENARIO = {"id": "S2", "title": "端口冲突→锚点→改答重装", "needs": "dind",
            # 桩路径：端口冲突交互锚点与镜像内容无关；真实 mcp-gw 的 uid-10001
            # EACCES（/run/config/mcp-gw.yaml 0600 属主 vs USER 10001）为 T-S1 镜像侧
            # 已知偏差，报告观察项如实记录，不在此重复付失败代价。
            "ensure": []}

HOG = "ts3-port-hog"
DIRP = "/work/mcp-s2"

STEPS = [
    {"anchor": "部署目录", "send": DIRP},
    {"anchor": "网关宿主监听端口", "send": "8202", "desc": "故意撞占位端口"},
    {"anchor": anchor_port_conflict(8202),
     "desc": "契约锚点：冲突提示出现且重新提问同项"},
    {"anchor": "网关宿主监听端口", "send": "8205", "desc": "改答新端口"},
    {"anchor": "镜像 tag", "send": ""},
    {"anchor": "镜像拉取源", "send": "", "desc": "DEPLOY_IMAGE_MIRROR（回车=ghcr 官方直连）"},
    {"anchor": "第一步·", "send": "gerrit,github"},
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


def run(ctx, dind):
    dind.docker_in(["rm", "-f", HOG], timeout=60)
    rc, out, err = dind.docker_in(
        ["run", "-d", "--name", HOG, "-p", "8202:80", "busybox:latest",
         "sleep", "900"], timeout=180)
    ctx.check("占位容器 %s 监听 8202" % HOG, rc == 0,
              (out.strip()[:20] or (err or "").strip()[:200]))
    try:
        ok, _ = run_install_steps(ctx, dind, "mcp-gw", STEPS, tag="-s2", network="host")
        if ok:
            assert_stack(ctx, dind, "mcp-gw", DIRP, [8205], tag="s2")
            rc, out, _ = dind.docker_in(
                ["ps", "--format", "{{.Names}}", "--filter", "name=%s" % HOG],
                timeout=30)
            ctx.check("占位容器全程存活（未误杀）", HOG in out, out.strip()[:60])
            env = dind_env_of(dind, DIRP + "/.env")
            portish = {k: v for k, v in env.items()
                       if "PORT" in k.upper() or "LISTEN" in k.upper()}
            ctx.check("mcp .env 监听端口改写为 8205", "8205" in portish.values(),
                      "PORT/LISTEN 类变量: %s" % portish)
            ctx.check("config.yaml 已生成（gen-config.py 产物）",
                      dind_file_nonempty(dind, DIRP + "/config.yaml"))
    finally:
        dind.docker_in(["rm", "-f", HOG], timeout=120)
        ctx.note("占位容器已清理（避免干扰后续场景端口断言）")
