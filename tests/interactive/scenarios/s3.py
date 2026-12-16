# -*- coding: utf-8 -*-
"""S3 升级/回滚交互（自包含 /work/gw-s3，端口 8210→8211→8210）。

A 初装基线 → B 改 .env 端口 → C 重入交互菜单 expect [U]升级（快照/渲染产物/容器重建断言）
→ D [R]回滚（恢复断言）。
依赖契约 §2：既有部署菜单锚点 `[U]升级` / `[R]回滚`（read -rsn1 裸字符应答）。
"""
import os
import re

from suite_lib import (ANCHOR_UPGRADE, ANCHOR_ROLLBACK, ANCHOR_DONE,
                       dind_compose_cat, dind_env_of, dind_file_nonempty,
                       dind_read_file, dind_snapshot_dir, dind_wait_stack_healthy)
from .common import gw_steps, assert_stack, run_install_steps, project_of_scheme

SCENARIO = {"id": "S3", "title": "升级/回滚交互", "needs": "dind"}

DIRP = "/work/gw-s3"
P0, P1 = 8210, 8211


def run(ctx, dind):
    # A 初装
    ok_a, _ = run_install_steps(ctx, dind, "devbox-gw", gw_steps(DIRP, P0), tag="-s3a")
    if not ok_a:
        ctx.check("S3 初装基线", False, "初装交互未走通，C/D 阶段未执行（见上方失败明细）")
        return
    project = project_of_scheme("devbox-gw")
    assert_stack(ctx, dind, "devbox-gw", DIRP, [P0], tag="s3基线")
    cid0, vol0, volc0 = _gw_baseline(dind, project)
    compose0 = dind_compose_cat(dind, DIRP)
    ctx.check("基线 compose.yml 含端口 %d" % P0, str(P0) in compose0)

    # B 改 .env
    dind.sh("sed -i 's/=%d$/=%d/' %s/.env" % (P0, P1, DIRP), timeout=30)
    env = dind_env_of(dind, DIRP + "/.env")
    ctx.check(".env 端口已改为 %d（模拟配置漂移）" % P1, str(P1) in set(env.values()),
              "DEPLOY_WEB_PORT=%r" % env.get("DEPLOY_WEB_PORT"))

    # C 升级（既有部署菜单）
    steps_c = [
        {"anchor": ANCHOR_UPGRADE, "send": "U", "raw": True,
         "desc": "契约锚点 [U]升级；read -rsn1 裸字符应答"},
        {"anchor": ANCHOR_DONE, "timeout": 900},
    ]
    ok_c, _ = run_install_steps(ctx, dind, "devbox-gw", steps_c, tag="-s3c")
    if ok_c:
        _assert_upgrade(ctx, dind, project, cid0, vol0, volc0)
    else:
        ctx.note("升级阶段未走通，回滚阶段照常执行（各自独立记录）")

    # D 回滚（既有部署菜单）
    steps_d = [
        {"anchor": ANCHOR_ROLLBACK, "send": "R", "raw": True,
         "desc": "契约锚点 [R]回滚（恢复最近快照）"},
        {"anchor": ANCHOR_DONE, "timeout": 900},
    ]
    ok_d, _ = run_install_steps(ctx, dind, "devbox-gw", steps_d, tag="-s3d")
    if ok_d:
        _assert_rollback(ctx, dind, project)


def _gw_baseline(dind, project):
    rc, out, _ = dind.docker_in(
        ["ps", "-q", "--filter", "label=com.docker.compose.project=%s" % project],
        timeout=30)
    ids = out.split()
    cid = ids[0] if ids else ""
    vol, volc = "", ""
    if cid:
        rc, out, _ = dind.docker_in(
            ["inspect", "--format",
             '{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}} {{end}}{{end}}', cid],
            timeout=30)
        vols = out.split()
        vol = vols[0] if vols else ""
        if vol:
            rc, out, _ = dind.docker_in(
                ["volume", "inspect", "--format", "{{.CreatedAt}}", vol], timeout=30)
            volc = out.strip()
    return cid, vol, volc


def _assert_upgrade(ctx, dind, project, cid0, vol0, volc0):
    snap = dind_snapshot_dir(dind, DIRP)
    ctx.check("升级快照目录存在（installer-snapshots/<ts>）", bool(snap), snap or "无快照目录")
    if snap:
        missing = [f for f in ("digest", "env.hash", "env.bak", "compose.yml")
                   if not dind_file_nonempty(dind, os.path.join(snap, f))]
        ctx.check("快照四件套非空(digest/env.hash/env.bak/compose.yml)", not missing,
                  ("缺失: %s" % missing) if missing else snap)
        h = dind_read_file(dind, os.path.join(snap, "env.hash"), 128).strip()
        ctx.check("env.hash 为 64 位十六进制", bool(re.fullmatch(r"[0-9a-f]{64}", h)),
                  "值=%r" % h[:80])
    compose1 = dind_compose_cat(dind, DIRP)
    ctx.check("升级后渲染产物 compose.yml 端口=%d" % P1, str(P1) in compose1,
              "8211 in compose.yml")
    cid1, vol1, volc1 = _gw_baseline(dind, project)
    ctx.check("容器已重建（容器 ID 变化）", bool(cid1) and cid1 != cid0,
              "%s → %s" % (cid0[:12], cid1[:12]))
    ctx.check("数据卷保持（卷名与 CreatedAt 不变）", vol0 and vol1 == vol0 and volc1 == volc0,
              "%s CreatedAt %s == %s" % (vol0, volc1, volc0))


def _assert_rollback(ctx, dind, project):
    env = dind_env_of(dind, DIRP + "/.env")
    ctx.check("回滚后 .env 端口恢复 %d" % P0, str(P0) in set(env.values()),
              "DEPLOY_WEB_PORT=%r" % env.get("DEPLOY_WEB_PORT"))
    compose = dind_compose_cat(dind, DIRP)
    ctx.check("回滚后 compose.yml 端口恢复 %d" % P0, str(P0) in compose)
    all_run, all_healthy, rows = dind_wait_stack_healthy(dind, project, timeout=200)
    ctx.check("回滚后栈全部 Up+healthy", all_run and all_healthy,
              "; ".join(r.split("\t")[0] + " " + r.split("\t")[1].split(",")[0]
                        for r in rows)[:240])
