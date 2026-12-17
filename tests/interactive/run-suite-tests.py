#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""deploy-suite 交互测试编排器（v27 T-S3）。

三层架构：宿主（编排）→ privileged docker:27-dind（隔离 daemon+work volume）→
套件容器（docker run -it --rm … deploy-suite:kit，pexpect 逐项 expect/sendline）。

用法：
  python3 tests/interactive/run-suite-tests.py                 # 默认序 S5→S2→S1→S3→S6（S4 SKIP）
  python3 tests/interactive/run-suite-tests.py S1              # 单场景
  python3 tests/interactive/run-suite-tests.py S5 S2 S1 S3 S6  # 指定序全矩阵
  python3 tests/interactive/run-suite-tests.py --with-ts S4    # 真实 tailnet 用例
  python3 tests/interactive/run-suite-tests.py --image /path/deploy-suite.tar
  python3 tests/interactive/run-suite-tests.py --timeout-scale 1.5   # 慢机放宽
  python3 tests/interactive/run-suite-tests.py --dind-api-port 8100  # dind 2375 发布到 127.0.0.1

镜像解析顺序：--image tar → 宿主 deploy-suite:kit → 用 common/deploy/Dockerfile.suite
现场构建（依赖 TS-1 交付物）。三者皆不可得时给出清晰提示并全场景 SKIP（不误报）。

产物：tests/interactive/artifacts/（交互日志/截屏/results-*.json）
      docs/部署方案集/reports/交互测试报告-<YYYYMMDD-HHMMSS>.md
退出码：有 FAIL=1，否则 0（SKIP 不计失败，报告中如实标注）。
"""
import argparse
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import suite_lib  # noqa: E402
from suite_lib import (  # noqa: E402
    Ctx, Dind, SUITE_IMAGE, TS_TOKEN_HOST, TS_TOKEN_DIND, DIND_IMAGE,
    docker_host, sh, write_report, copy_report_to_repo,
)
from scenarios import REGISTRY, by_id  # noqa: E402


def repo_root():
    """脚本位于 tests/interactive/ → 仓库根为其祖父目录（git 优先）。"""
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(os.path.join(here, "..", ".."))
    rc, out, _ = sh(["git", "-C", root, "rev-parse", "--show-toplevel"], timeout=20)
    return out.strip() if rc == 0 else root


def ensure_host_image(ctx, image_arg):
    """宿主层解析套件镜像。返回 (ok, 来源描述, 失败原因)。"""
    if image_arg:
        if not os.path.isfile(image_arg):
            return False, None, "--image 指定的 tar 不存在：%s" % image_arg
        rc, out, err = sh(["docker", "load", "-i", image_arg], timeout=900)
        if rc != 0:
            return False, None, "--image tar docker load 失败：%s" % \
                ((err or out).strip()[:300])
        return True, "tar(%s)" % image_arg, None
    rc, _, _ = docker_host(["image", "inspect", "--format", "{{.Id}}", SUITE_IMAGE])
    if rc == 0:
        rc, out, _ = docker_host(["image", "inspect", "--format", "{{.Id}}", SUITE_IMAGE])
        ctx.suite_image_id = (out.strip() or "")[:19]
        return True, "host-image(%s)" % ctx.suite_image_id, None
    ctx.note("宿主无 %s，尝试现场构建（依赖 TS-1 交付 Dockerfile.suite）" % SUITE_IMAGE)
    rc, out, err = sh(["docker", "build", "-q", "-f",
                       os.path.join(ctx.repo_root, "common/deploy/Dockerfile.suite"),
                       "-t", SUITE_IMAGE, ctx.repo_root], timeout=1800)
    if rc != 0:
        hint = ("套件镜像不可得：--image 未提供 tar、宿主无 %s 镜像、"
                "现场构建失败（Dockerfile.suite 为 TS-1 交付物，未合入则必然失败）。"
                "构建错误节选：%s。修复路径：① 合入 TS-1 后重跑；"
                "② docker build -f common/deploy/Dockerfile.suite -t %s . 后重跑；"
                "③ 提供 tar：--image /path/to/deploy-suite.tar" %
                (SUITE_IMAGE, (err or out).strip()[-300:], SUITE_IMAGE))
        return False, None, hint
    rc, out, _ = docker_host(["image", "inspect", "--format", "{{.Id}}", SUITE_IMAGE])
    ctx.suite_image_id = (out.strip() or "")[:19]
    return True, "build(%s)" % ctx.suite_image_id, None


def main():
    ap = argparse.ArgumentParser(
        description="deploy-suite 交互测试编排器（S1~S5，dind 隔离 + pexpect 驱动）")
    ap.add_argument("scenarios", nargs="*",
                    help="场景 ID（S1 S2 S3 S4 S5 S6），缺省=默认序 S5→S2→S1→S3→S6（S4 需 --with-ts）")
    ap.add_argument("--image", default=None,
                    help="deploy-suite 镜像 tar（docker load 格式）；缺省=宿主 %s 或现场构建" % SUITE_IMAGE)
    ap.add_argument("--with-ts", action="store_true",
                    help="启用 S4（真实 tailnet 操作：authkey 入网 + TS_API_KEY 删除旧节点）")
    ap.add_argument("--timeout-scale", type=float, default=1.0,
                    help="锚点/断言超时系数（慢机放宽，默认 1.0）")
    ap.add_argument("--dind-api-port", type=int, default=None,
                    help="可选：dind daemon 2375 发布到宿主 127.0.0.1:<port>（端口池 8100+ 起避开现役）")
    ap.add_argument("--artifacts", default=None, help="产物目录（默认 tests/interactive/artifacts）")
    ap.add_argument("--report-repo", default=os.path.join("docs", "部署方案集", "reports"),
                    help="仓库报告目录（默认 docs/部署方案集/reports）")
    ap.add_argument("--no-cleanup", action="store_true",
                    help="结束后保留 dind 便于排查（默认删除）")
    args = ap.parse_args()

    mods = by_id()
    ids = args.scenarios or [m.SCENARIO["id"] for m in REGISTRY]
    unknown = [i for i in ids if i not in mods]
    if unknown:
        ap.error("未知场景 ID: %s（可选：S1 S2 S3 S4 S5 S6）" % ", ".join(unknown))

    root = repo_root()
    artifacts = args.artifacts or os.path.join(root, "tests", "interactive", "artifacts")
    os.makedirs(artifacts, exist_ok=True)
    ctx = Ctx(root, artifacts, tscale=args.timeout_scale, with_ts=args.with_ts)

    host_ok, src, reason = ensure_host_image(ctx, args.image)
    ctx.suite_image = SUITE_IMAGE if host_ok else None
    ctx.suite_image_src = src or ""
    ctx.suite_image_skip_reason = reason or ""
    ctx.extra_env_note.append("宿主套件镜像：%s" % (src or reason.splitlines()[0]))

    need_dind = [i for i in ids if "dind" in mods[i].SCENARIO.get("needs", "")]
    dind = None
    try:
        if need_dind and host_ok:
            dind = Dind(ctx, "ts3-dind-%s" % ctx.run_id, "/tmp/ts3-work-%s" % ctx.run_id,
                        api_port=args.dind_api_port)
            dind.up()
            ctx.dind = dind
            ctx.note("dind 就绪：容器 %s（镜像 %s）/ 宿主工作目录 %s → dind:%s%s" %
                     (dind.name, DIND_IMAGE, dind.work_dir, "/work",
                      ("；api 发布 127.0.0.1:%d→2375" % args.dind_api_port)
                      if args.dind_api_port else ""))
            if dind.token_mounted:
                ctx.note("ts_token 已挂载：%s → %s:ro（S4 前置就绪）" %
                         (TS_TOKEN_HOST, TS_TOKEN_DIND))
            rc, out, err = dind.load_image(SUITE_IMAGE)
            if rc != 0:
                reason = ("套件镜像注入 dind 失败（docker save|load）：%s" %
                          ((err or out).strip()[:300]))
                host_ok = False
                ctx.suite_image_skip_reason = reason
            else:
                stub_ok, stub_err = dind.build_stub()
                if stub_ok:
                    ctx.note("桩镜像就绪：busybox 构建 %s 并 retag 为 %d 个应用镜像名"
                             "（compose pull_policy=always 时直接拉真实镜像，桩为兜底）" %
                             (suite_lib.STUB_IMAGE, len(suite_lib.stub_targets(suite_lib.GHCR_NS))))
                else:
                    ctx.note("桩镜像构建失败（不阻断，compose 拉真实镜像）：%s" % stub_err)
                # always-pull 方案的真实镜像预拉（retry）：部署时 always-pull 退化为 manifest 比对。
                # 按所选场景聚合需要预拉的真实镜像（SCENARIO["ensure"]，ns 相对名）；
                # S3/S5 等纯桩场景为空 → 完全跳过预拉（ssh:latest 网络拉取极慢，无需者不付代价）。
                ns = dind._ghcr_ns()
                want = sorted({r for _sid in ids
                               for r in mods[_sid].SCENARIO.get("ensure", [])})
                ok_imgs, bad_imgs = [], []
                if want:
                    refs = [ns + "/" + r for r in want]
                    ctx.note("真实镜像预拉（按场景需要）：%s" % ", ".join(refs))
                    try:
                        ok_imgs, bad_imgs = dind.ensure_images(refs, retries=1, timeout=240)
                    except Exception as exc:  # 预拉异常不阻断
                        ctx.note("真实镜像预拉异常（不阻断）：%s" % exc)
                    if ok_imgs:
                        ctx.note("真实镜像预拉成功：%s（部署时 always-pull 秒级比对）" %
                                 ", ".join(ok_imgs))
                    if bad_imgs:
                        ctx.note("真实镜像预拉失败（不阻断，部署时由 compose 重试）：%s" %
                                 "; ".join(bad_imgs))
                else:
                    ctx.note("本批场景无需真实镜像（纯桩路径），跳过预拉")
                # 预拉后封锁 registry：安装器无条件 docker pull 对桩镜像秒败（走 ins_warn 分支），
                # 避免套件侧真实层下载停滞（详见 suite_lib.Dind.block_registry）
                blocked, berr = dind.block_registry()
                ctx.note("registry 封锁（ghcr.io→127.0.0.1）：%s%s" %
                         ("已生效" if blocked else "失败（不影响，仅退化为慢路径）",
                          "" if blocked else "：%s" % (berr or "")[:80]))
        for sid in ids:
            mod = mods[sid]
            sc = mod.SCENARIO
            need = sc.get("needs", "image")
            ctx.begin_scenario(sid, sc["title"])
            if sc.get("with_ts") and not args.with_ts:
                ctx.skip_scenario("--with-ts 未开启（涉及真实 tailnet，缺省 SKIP）")
                continue
            if not host_ok:
                ctx.skip_scenario(ctx.suite_image_skip_reason)
                continue
            if "dind" in need and dind is None:
                ctx.skip_scenario("该场景需要 dind，但本环境 dind 未就绪")
                continue
            try:
                mod.run(ctx, dind if "dind" in need else None)
            except suite_lib.ScenarioFail as e:
                ctx.check("%s 未捕获的剧本失败" % sid, False, str(e))
            except Exception as e:  # 框架级兜底：单场景异常不吞掉矩阵其余部分
                import traceback
                ctx.check("%s 框架异常" % sid, False,
                          "%s: %s | %s" % (type(e).__name__, e,
                                           traceback.format_exc()[-400:]))
            finally:
                if ctx.current:
                    ctx.current.finalize()
    finally:
        if dind and not args.no_cleanup:
            dind.down()
            ctx.note("dind 已清理（--no-cleanup 可保留）")

    extra = "镜像来源 %s · 场景 %s" % (src or "无", ",".join(ids))
    md, js = write_report(ctx, extra=extra)
    report_repo = os.path.join(root, args.report_repo)
    repo_md = copy_report_to_repo(ctx, md, report_repo)

    print("")
    print("==== T-S3 交互测试结果 ====")
    for r in ctx.results:
        print("  %-3s %-16s %s" % (r.id, r.title, r.status))
    print("报告：%s" % repo_md)
    print("产物：%s（交互日志/截屏/results JSON）" % artifacts)
    failed = any(r.status == "FAIL" for r in ctx.results)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
