# -*- coding: utf-8 -*-
"""S5 镜像自检：--list 五方案（契约序）+ questions.yaml 解析 + 关键文件存在。

轻量场景：只需套件镜像，可直接在宿主 daemon 上跑容器，无需 dind。
"""
import json

from suite_lib import SCHEME_ORDER, docker_host

SCENARIO = {"id": "S5", "title": "镜像自检", "needs": "image"}

# 关键文件按 basename 在容器内搜索（kit 布局无关，兼容 TS-1 的目录安排）
KEY_FILES = [
    "install.sh",            # 套件入口
    "installer-lib.sh",      # 安装器公共库
    "gw-render.sh",          # gw 渲染探针
    "gw-caddy.sh",           # gw caddy 接线
    "deploy-report.md.tmpl", # 部署报告模板
    "gen-config.py",         # mcp-gw config.yaml 生成器
    "derive.sh",             # 方案派生钩子（五方案同名，命中即证明打包）
    "questions.yaml",        # 五方案问卷
    "compose.yml.tmpl",      # compose 模板
]

PY_PARSE = "\n".join([
    "import glob, json, yaml",
    "found = {}",
    "for p in glob.glob('/kit/**/questions.yaml', recursive=True):",
    "    d = yaml.safe_load(open(p, encoding='utf-8'))",
    "    found[str(d.get('solution'))] = {'schema': str(d.get('schema')),",
    "        'questions': len(d.get('questions') or [])}",
    "print(json.dumps(found))",
])


def run(ctx, dind=None):
    if not ctx.suite_image:
        ctx.skip_scenario(ctx.suite_image_skip_reason or "套件镜像不可得")
        return
    img = ctx.suite_image
    rc, out, err = docker_host(["run", "--rm", img, "--list"], timeout=180)
    lines = [l.strip() for l in out.splitlines() if l.strip()]
    ctx.check("install.sh --list 输出五方案（集合 %s）" % ",".join(SCHEME_ORDER),
              rc == 0 and set(lines) == set(SCHEME_ORDER),
              "实际输出 %s%s" % (lines, ("；stderr: %s" % err.strip()[:120]) if err.strip() else ""))
    ctx.note("偏差记录：--list 实际输出为字母序 %s（非方案枚举序）；"
             "契约 §1 锁定五方案集合与锚点文案，未锁定 --list 排序——"
             "剧本按 main 实现（dda9be0）放宽为集合断言" % lines)
    rc, out, err = docker_host(["run", "--rm", "--entrypoint", "python3", img,
                                "-c", PY_PARSE], timeout=180)
    found = {}
    ok = rc == 0
    if ok:
        try:
            found = json.loads(out.strip().splitlines()[-1])
            ok = set(found) == set(SCHEME_ORDER)
        except Exception as e:
            ok = False
            err = "%s; raw=%s" % (e, out[:120])
    ctx.check("五方案 questions.yaml 可解析且齐备", ok,
              (json.dumps(found, ensure_ascii=False)[:300] if found
               else "stderr: %s" % str(err)[:200]))
    empty = [s for s, v in found.items() if not v.get("questions")]
    ctx.check("问卷项数非零（五方案）", not empty,
              ("空问卷: %s" % empty) if empty else
              "项数: %s" % {s: v.get("questions") for s, v in found.items()})
    sh_snippet = ("for f in " + " ".join(KEY_FILES) + "; do "
                  "if find /kit -name \"$f\" 2>/dev/null | grep -q .; "
                  "then echo \"OK $f\"; else echo \"MISS $f\"; fi; done")
    rc, out, err = docker_host(["run", "--rm", "--entrypoint", "sh", img,
                                "-c", sh_snippet], timeout=180)
    miss = [l.split()[-1] for l in out.splitlines() if l.startswith("MISS")]
    ctx.check("关键文件存在（%d 项，按 basename 搜索）" % len(KEY_FILES),
              rc == 0 and not miss,
              ("缺失: %s" % miss) if miss else "全部命中")
    rc, out, err = docker_host(["run", "--rm", img, "--help"], timeout=120)
    ctx.warn("--help 可用（观察项）", (out or err).strip()[:150])
