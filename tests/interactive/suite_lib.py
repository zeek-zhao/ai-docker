# -*- coding: utf-8 -*-
"""suite_lib — deploy-suite 交互测试框架公共库（v27 T-S3）。

架构（三层）：
  宿主（编排层，docker CLI via subprocess）
    └─ privileged docker:27-dind（ts3-dind-<runid>，volume 挂 /work，可选挂 ts_token）
         └─ deploy-suite 套件容器（docker run -it --rm … --scheme <ID>，由 pexpect 驱动交互）

职责：
  - DindEnv       dind 拉起/健康等待/镜像注入/桩镜像 retag/清理（骨架参考 oneclick-e2e.sh）
  - SuiteSession  pexpect 驱动套件容器交互（expect_exact 锚点 + sendline 答卷）
  - Ctx           全局上下文：断言记录、场景注册、报告生成（markdown + JSON）
  - 断言助手      dind 内 compose config 校验 / 容器 healthy 轮询 / .env 与渲染产物 / 端口冲突

契约依据：docs/tasks/套件接口契约-20261216.md（锚点文案/问卷交互契约/TS 集成）。
锚点字符串必须逐字来自契约，禁止改写。
"""

from __future__ import annotations

import datetime
import json
import os
import re
import shlex
import subprocess
import sys
import time

try:
    import pexpect
except ImportError:  # pragma: no cover
    pexpect = None


# ---------------------------------------------------------------------------
# 常量
# ---------------------------------------------------------------------------

DIND_IMAGE = os.environ.get("TS3_DIND_IMAGE", "docker:27-dind")
SUITE_IMAGE = os.environ.get("TS3_SUITE_IMAGE", "deploy-suite:kit")
HOST_SOCK = "/var/run/docker.sock"
WORK_MOUNT = "/work"
TS_TOKEN_HOST = "/home/jenkins/zeek_work/.secrets/ts_token"
TS_TOKEN_DIND = "/run/secrets/ts_token"
TS_API_KEY_HINT = "TS_API_KEY"

# 契约锚点（逐字，来自 docs/tasks/套件接口契约-20261216.md §2）
ANCHOR_WORK_MISSING = "未检测到 /work 挂载"
ANCHOR_WORK_PREFIX = "宿主 WORK="
ANCHOR_MENU = "==== 一键部署 · 请选择方案 ===="
ANCHOR_DONE = "部署完成"
ANCHOR_UPGRADE = "[U]升级"
ANCHOR_ROLLBACK = "[R]回滚"

def anchor_port_conflict(port):
    """契约锚点：`端口 <N> 已被占用`。"""
    return "端口 %d 已被占用" % port

# 契约方案 ID 序（install.sh --list 输出此序）
SCHEME_ORDER = ["devbox-gw", "devbox-ssh", "devbox-dsh", "magpie-gw", "mcp-gw"]

# ghcr 命名空间（与 questions.yaml image_repo 一致，用于桩镜像 retag）
GHCR_NS = "ghcr.io/rollingwireless"

# S1 各栈期望发布的宿主端口（dind 内）
S1_EXPECTED_PORTS = {
    "devbox-gw": [8200],
    "devbox-ssh": [8201, 2322],
    "mcp-gw": [8202],
    "magpie-gw": [8203],
    "devbox-dsh": [8204, 2324],
}

STUB_IMAGE = "ts3-probe-stub"
STUB_DOCKERFILE = "\n".join([
    "FROM busybox:latest",
    "RUN mkdir -p /usr/local/bin /bin8 && \\",
    "    printf '#!/bin/sh\\ncase \" $* \" in *\" -w \"*) echo 200 ;; *) echo \"HTTP/1.1 200 OK\" ;; esac\\nexit 0\\n' > /usr/local/bin/curl && chmod +x /usr/local/bin/curl && \\",
    "    printf '#!/bin/sh\\necho \"  HTTP/1.1 200 OK\"\\nexit 0\\n' > /usr/local/bin/wget && chmod +x /usr/local/bin/wget && \\",
    "    printf '#!/bin/sh\\nexit 0\\n' > /usr/local/bin/tailscale && chmod +x /usr/local/bin/tailscale && \\",
    "    printf '#!/bin/sh\\nexec sleep 100000\\n' > /entry.sh && chmod +x /entry.sh",
    'CMD ["/entry.sh"]',
])

# 桩覆盖的应用镜像名（compose 模板 image 派生 ${DEPLOY_IMAGE} 与固定 sidecar 镜像）
STUB_TARGETS = [
    "ghcr.io/rollingwireless/devbox-gw:latest",
    "ghcr.io/rollingwireless/devbox-ssh:latest",
    "ghcr.io/rollingwireless/devbox-dsh:latest",
    "ghcr.io/rollingwireless/magpie:latest",
    "ghcr.io/rollingwireless/tailscale:latest",
    "ghcr.io/rollingwireless/mcp-gw:latest",
    "ghcr.io/rollingwireless/mcp-gw:final",
]


# ---------------------------------------------------------------------------
# 小工具
# ---------------------------------------------------------------------------

def now_ts():
    return datetime.datetime.now().strftime("%Y%m%d-%H%M%S")


def sh(cmd, timeout=300, check=False, input_bytes=None):
    """宿主 shell 命令，返回 (rc, stdout, stderr)。"""
    p = subprocess.run(cmd, capture_output=True, timeout=timeout,
                       input=input_bytes, shell=isinstance(cmd, str))
    rc = p.returncode
    out = (p.stdout or b"").decode("utf-8", "replace")
    err = (p.stderr or b"").decode("utf-8", "replace")
    if check and rc != 0:
        raise RuntimeError("cmd failed rc=%s: %s\n%s" % (rc, cmd, err or out))
    return rc, out, err


def docker_host(args, timeout=300, check=False):
    """宿主 docker CLI（仅编排层：dind/套件容器/桩容器管理）。"""
    return sh(["docker"] + args, timeout=timeout, check=check)


def b64(text):
    import base64
    return base64.b64encode(text.encode("utf-8")).decode("ascii")


def parse_published_ports(ps_out):
    """从 docker ps --format '{{.Names}}\\t{{.Ports}}' 提取宿主发布端口集合。

    返回 {container: [host_port, ...]}。
    """
    result = {}
    for line in ps_out.splitlines():
        if not line.strip():
            continue
        parts = line.split("\t", 1)
        name = parts[0]
        ports = parts[1] if len(parts) > 1 else ""
        got = set()
        # 匹配 0.0.0.0:8200->8888/tcp 或 [::]:8200->... 或 127.0.0.1:8200->...
        for m in re.finditer(r"(?:\d{1,3}(?:\.\d{1,3}){3}|\[::[0-9a-f:]*\]):(\d+)->", ports):
            got.add(int(m.group(1)))
        result[name] = sorted(got)
    return result


# ---------------------------------------------------------------------------
# 结果记录
# ---------------------------------------------------------------------------

class Check:
    def __init__(self, name, kind, status, detail=""):
        self.name = name
        self.kind = kind        # anchor | artifact | probe
        self.status = status    # pass | fail | warn | skip
        self.detail = detail

    def as_dict(self):
        return {"name": self.name, "kind": self.kind, "status": self.status,
                "detail": self.detail}


class ScenarioResult:
    def __init__(self, sid, title):
        self.id = sid
        self.title = title
        self.status = "SKIP"     # SKIP | PASS | FAIL | WARN
        self.skip_reason = ""
        self.started = ""
        self.ended = ""
        self.checks = []
        self.anchor_hit = 0
        self.anchor_miss = 0
        self.logs = []

    @property
    def failed(self):
        return any(c.status == "fail" for c in self.checks)

    @property
    def warned(self):
        return any(c.status == "warn" for c in self.checks)

    def finalize(self):
        if self.status == "SKIP":
            return
        if self.failed:
            self.status = "FAIL"
        elif self.warned:
            self.status = "WARN"
        else:
            self.status = "PASS"
        self.ended = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")


# ---------------------------------------------------------------------------
# 全局上下文
# ---------------------------------------------------------------------------

class Ctx:
    """一次 run-suite-tests 执行的共享上下文。"""

    def __init__(self, repo_root, artifacts, tscale=1.0, with_ts=False):
        self.repo_root = repo_root
        self.artifacts = artifacts
        self.tscale = tscale
        self.with_ts = with_ts
        self.run_id = now_ts()
        self.results = []          # ScenarioResult[]
        self.run_notes = []        # 场景外运行备注
        self.current = None        # 当前 ScenarioResult
        self.suite_image = None    # 套件镜像 ref（宿主与 dind 同名）
        self.suite_image_id = ""
        self.suite_image_src = ""  # tar | host-image | build | none
        self.suite_image_skip_reason = ""
        self.dind = None
        self.extra_env_note = []

    # -- 场景与断言 ---------------------------------------------------------

    def begin_scenario(self, sid, title):
        r = ScenarioResult(sid, title)
        r.started = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        self.results.append(r)
        self.current = r
        return r

    def skip_scenario(self, reason):
        assert self.current is not None
        self.current.skip_reason = reason
        self.current.finalize()

    def check(self, name, ok, detail="", kind="artifact", warn_only=False):
        """记录一条断言。warn_only=True 时失败降级为 warn（观察项）。"""
        st = "pass" if ok else ("warn" if warn_only else "fail")
        c = Check(name, kind, st, detail)
        self.current.checks.append(c)
        return ok

    def warn(self, name, detail=""):
        return self.check(name, False, detail, kind="probe", warn_only=True)

    def note(self, detail):
        """纯记录，不影响结果。场景外调用进入 run_notes（报告的环境信息节）。"""
        if self.current is None:
            self.run_notes.append(detail)
            return
        c = Check("note", "note", "skip", detail)
        self.current.checks.append(c)

    def count_anchor(self, hit=True):
        if hit:
            self.current.anchor_hit += 1
        else:
            self.current.anchor_miss += 1

    def log_path(self, sid, tag):
        name = "%s-%s-%s.log" % (sid, tag, self.run_id)
        return os.path.join(self.artifacts, name)



# ---------------------------------------------------------------------------
# dind 编排（骨架参考 oneclick-e2e.sh 的 dind 段）
# ---------------------------------------------------------------------------

class Dind:
    def __init__(self, ctx, name, work_volume, api_port=None):
        self.ctx = ctx
        self.name = name          # ts3-dind-<runid>
        self.work_volume = work_volume
        self.api_port = api_port  # 可选：2375 发布到宿主 127.0.0.1:<port>
        self.token_mounted = os.path.isfile(TS_TOKEN_HOST)

    def up(self):
        docker_host(["rm", "-f", self.name], timeout=120)
        args = ["run", "-d", "--privileged", "--name", self.name,
                "-v", "%s:%s" % (self.work_volume, WORK_MOUNT)]
        if self.token_mounted:
            args += ["-v", "%s:%s:ro" % (TS_TOKEN_HOST, TS_TOKEN_DIND)]
        if self.api_port:
            args += ["-p", "127.0.0.1:%d:2375" % self.api_port]
        args += [DIND_IMAGE,
                 "dockerd", "--host=unix:///var/run/docker.sock",
                 "--host=tcp://0.0.0.0:2375"]
        rc, out, err = docker_host(args, timeout=300, check=True)
        # 等 daemon 就绪
        deadline = time.time() + 90
        while time.time() < deadline:
            rc, out, _ = self.docker_in(["info"], timeout=30)
            if rc == 0:
                return True
            time.sleep(1.5)
        raise RuntimeError("dind daemon 90s 内未就绪")

    def dex(self, args, timeout=300):
        """docker exec <dind> <args...>，返回 (rc, stdout, stderr)。"""
        return docker_host(["exec", self.name] + args, timeout=timeout)

    def sh(self, script, timeout=300):
        """dind 容器内 shell。"""
        return docker_host(["exec", self.name, "sh", "-c", script], timeout=timeout)

    def docker_in(self, args, timeout=300):
        """dind 内 daemon 的 docker CLI。"""
        return docker_host(["exec", self.name, "docker"] + args, timeout=timeout)

    def load_image(self, host_image, timeout=900):
        """宿主镜像 → dind。"""
        p1 = subprocess.Popen(["docker", "save", host_image], stdout=subprocess.PIPE)
        p2 = subprocess.Popen(["docker", "exec", "-i", self.name, "docker", "load", "-q"],
                              stdin=p1.stdout, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE)
        p1.stdout.close()
        out, err = p2.communicate(timeout=timeout)
        return p2.returncode, out.decode("utf-8", "replace"), err.decode("utf-8", "replace")

    def ensure_busybox(self, timeout=300):
        rc, _, _ = self.docker_in(["image", "inspect", "busybox:latest"], timeout=60)
        if rc == 0:
            return True
        rc, out, err = self.load_image("busybox:latest", timeout=timeout)
        if rc != 0:
            # 网络可达时直接 pull
            rc, out, err = self.docker_in(["pull", "-q", "busybox:latest"], timeout=timeout)
            return rc == 0
        return True

    def build_stub(self):
        """构建探针桩镜像并 retag 为各应用镜像名（见 README「桩镜像」节）。"""
        ok, miss = self.ensure_busybox()
        if not ok:
            return False, "busybox 注入 dind 失败（无网络且宿主无 busybox）"
        payload = b64(STUB_DOCKERFILE)
        rc, out, err = self.sh(
            "mkdir -p /tmp/ts3-stub && echo %s | base64 -d > /tmp/ts3-stub/Dockerfile" % payload,
            timeout=60)
        if rc != 0:
            return False, "写桩 Dockerfile 失败: %s" % err.strip()[:200]
        rc, out, err = self.docker_in(["build", "-q", "-t", STUB_IMAGE, "/tmp/ts3-stub"],
                                      timeout=300)
        if rc != 0:
            return False, "桩镜像构建失败: %s" % (err or out).strip()[:300]
        for ref in STUB_TARGETS:
            self.docker_in(["tag", STUB_IMAGE, ref], timeout=60)
        return True, ""

    def install_fake_tailscale_guard(self):
        """标记当前 tailscale:latest 是桩（S4 前需要 rmi 后拉真镜像）。"""
        return STUB_TARGETS[4]

    def down(self):
        docker_host(["rm", "-f", self.name], timeout=180)
        # 工作卷随 dind 容器销毁；尽力而为（被占用时留给 docker 自动回收）
        docker_host(["volume", "rm", self.work_volume], timeout=60)

    def __enter__(self):
        self.up()
        return self

    def __exit__(self, *exc):
        self.down()


# ---------------------------------------------------------------------------
# dind 内断言助手
# ---------------------------------------------------------------------------

def dind_container_inspect(dind, name, fmt="{{.Id}}"):
    rc, out, _ = dind.docker_in(["inspect", "--format", fmt, name], timeout=60)
    return (out.strip(), None) if rc == 0 else (None, out.strip())

def dind_ps_by_label(dind, label_key, label_val):
    fmt = "{{.Names}}\\t{{.Status}}\\t{{.Ports}}\\t{{.Image}}"
    rc, out, err = dind.docker_in(
        ["ps", "-a", "--format", fmt,
         "--filter", "label=%s=%s" % (label_key, label_val)], timeout=60)
    return rc, out, err

def dind_project_of(dind, container):
    """反查容器所属 compose 项目名。"""
    rc, out, _ = dind.docker_in(
        ["inspect", "--format",
         "{{index .Config.Labels \"com.docker.compose.project\"}}", container],
        timeout=60)
    return out.strip() if rc == 0 else ""

def dind_compose_config_ok(dind, project, compose_dir):
    """dind 内 `docker compose config -q` 校验渲染产物。"""
    rc, out, err = dind.docker_in(
        ["compose", "-p", project, "-f", os.path.join(compose_dir, "compose.yml"),
         "config", "-q"], timeout=120)
    return rc == 0, (err or out).strip()[:300]

def dind_compose_cat(dind, compose_dir, path="compose.yml"):
    rc, out, _ = dind.sh("cat %s 2>/dev/null" % shlex.quote(os.path.join(compose_dir, path)),
                         timeout=60)
    return out if rc == 0 else ""

def dind_file_nonempty(dind, path):
    rc, _, _ = dind.dex(["test", "-s", path], timeout=30)
    return rc == 0

def dind_glob(dind, pattern):
    rc, out, _ = dind.sh("ls -1 %s 2>/dev/null" % shlex.quote(pattern), timeout=30)
    return [l.strip() for l in out.splitlines() if l.strip()] if rc == 0 else []

def dind_read_file(dind, path, max_bytes=4000):
    rc, out, _ = dind.sh("head -c %d %s" % (max_bytes, shlex.quote(path)), timeout=30)
    return out if rc == 0 else ""

def dind_env_of(dind, path):
    """读 .env 为 dict。"""
    text = dind_read_file(dind, path, 20000)
    env = {}
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, _, v = line.partition("=")
        env[k.strip()] = v.strip().strip('"')
    return env

def dind_wait_stack_healthy(dind, project, timeout=150, require_healthy=True):
    """轮询某 compose 项目的容器状态。返回 (all_running, all_healthy, rows)。超时返回当前态。"""
    deadline = time.time() + timeout
    rows = []
    while True:
        rc, out, _ = dind.docker_in(
            ["ps", "-a", "--format",
             "{{.Names}}\\t{{.Status}}\\t{{.Label \"com.docker.compose.project\"}}",
             "--filter", "label=com.docker.compose.project=%s" % project],
            timeout=60)
        rows = [l for l in out.splitlines() if l.strip()]
        if rows:
            running = [r for r in rows if "Up" in r.split("\t")[1]]
            healthy = [r for r in running if "(healthy)" in r]
            if len(running) == len(rows) and (not require_healthy or len(healthy) == len(running)):
                return True, (len(healthy) == len(running)), rows
        if time.time() >= deadline:
            running = [r for r in rows if "Up" in r.split("\t")[1]]
            healthy = [r for r in running if "(healthy)" in r]
            return (len(running) == len(rows) and bool(rows)), \
                (bool(running) and len(healthy) == len(running)), rows
        time.sleep(3)

def dind_published_ports(dind):
    rc, out, _ = dind.docker_in(
        ["ps", "--format", "{{.Names}}\\t{{.Ports}}"], timeout=60)
    return parse_published_ports(out)

def dind_net_dns_probe(dind, net, name):
    """busybox nslookup 验证 dind 内 DNS 记录存在。"""
    rc, out, err = dind.docker_in(
        ["run", "--rm", "--network", net, "busybox:latest", "nslookup", name],
        timeout=90)
    return rc == 0, (out + err).strip()[:300]

def dind_exec_in_container(dind, container, args, timeout=60):
    """dind 内 `docker exec <container> <args…>`。"""
    return docker_host(["exec", dind.name, "docker", "exec", container] + args,
                       timeout=timeout)

def dind_latest_report(dind, reports_dir):
    files = dind_glob(dind, os.path.join(reports_dir, "*.md"))
    return files[-1] if files else ""

def dind_snapshot_dir(dind, compose_dir):
    base = os.path.join(compose_dir, "installer-snapshots")
    dirs = dind_glob(dind, os.path.join(base, "*"))
    return dirs[-1] if dirs else ""

# ---------------------------------------------------------------------------
# 套件容器交互（pexpect）
# ---------------------------------------------------------------------------

class ScenarioFail(Exception):
    pass


class SuiteSession:
    """一次 `docker run -it --rm … deploy-suite:kit` 交互会话。"""

    def __init__(self, ctx, dind, scheme=None, network=None, extra_args=None,
                 with_token=False, log_path=None, name_suffix=""):
        if pexpect is None:
            raise RuntimeError("缺少 pexpect 模块（python3 -m pip install pexpect）")
        self.ctx = ctx
        self.dind = dind
        self.log_path = log_path or ctx.log_path(ctx.current.id, scheme or "menu")
        self.name = "ts3-suite-%s-%s%s" % (ctx.run_id, scheme or "menu", name_suffix)
        args = ["run", "-it", "--rm", "--name", self.name,
                "-v", "%s:%s" % (HOST_SOCK, HOST_SOCK),
                "-v", "%s:%s" % (dind.work_volume, WORK_MOUNT)]
        if with_token and dind.token_mounted:
            args += ["-v", "%s:%s:ro" % (TS_TOKEN_DIND, TS_TOKEN_DIND)]
        if network:
            args += ["--network", network]
        if extra_args:
            args += extra_args
        args += [ctx.suite_image]
        if scheme:
            args += ["--scheme", scheme]
        # 经 docker exec -it 进入 dind 再起套件容器
        self.argv = ["docker", "exec", "-it", dind.name, "docker"] + args
        self.child = None
        self._log_fh = None

    def spawn(self):
        os.makedirs(os.path.dirname(self.log_path), exist_ok=True)
        self._log_fh = open(self.log_path, "w", encoding="utf-8")
        self.child = pexpect.spawn(
            self.argv[0], self.argv[1:],
            encoding="utf-8", codec_errors="replace", timeout=60)
        # 大窗口防 80 列折行破坏锚点匹配（长中文 prompt 一行需 >200 列）
        self.child.setwinsize(60, 500)
        self.child.logfile_read = self._log_fh
        return self.child

    def close(self):
        try:
            if self.child and not self.child.closed:
                self.child.close(force=True)
        except Exception:
            pass
        if self._log_fh:
            try:
                self._log_fh.flush()
                self._log_fh.close()
            except Exception:
                pass
        # 兜底清容器
        docker_host(["rm", "-f", self.name], timeout=60)
        self.ctx.current.logs.append(self.log_path)

    def dump(self, why):
        """锚点 miss / EOF 截屏：把 pexpect 缓冲尾部 dump 到 .miss.txt。"""
        buf = ""
        try:
            buf = self.child.before or ""
        except Exception:
            pass
        path = self.log_path.replace(".log", ".miss.txt")
        try:
            with open(path, "w", encoding="utf-8") as fh:
                fh.write("why: %s\n--- pexpect.before tail ---\n%s\n" %
                         (why, buf[-6000:]))
        except Exception:
            path = ""
        return path

    def expect(self, anchor, timeout, optional=False):
        """expect_exact 等待锚点。miss：optional→False 返回；否则抛 ScenarioFail。"""
        try:
            self.child.expect_exact(anchor, timeout=timeout)
            self.ctx.count_anchor(hit=True)
            return True
        except pexpect.TIMEOUT:
            self.ctx.count_anchor(hit=False)
            if optional:
                return False
            path = self.dump("timeout waiting anchor: %r" % anchor)
            raise ScenarioFail("锚点超时 %ds 未命中: %r（截屏: %s；全量日志: %s）" %
                               (int(timeout), anchor, path, self.log_path))
        except pexpect.EOF:
            self.ctx.count_anchor(hit=False)
            if optional:
                return False
            path = self.dump("EOF while waiting anchor: %r" % anchor)
            status = ""
            try:
                status = "exitstatus=%s signalstatus=%s" % (self.child.exitstatus,
                                                            self.child.signalstatus)
            except Exception:
                pass
            raise ScenarioFail("进程提前退出（%s）等待锚点: %r（截屏: %s；全量日志: %s）" %
                               (status, anchor, path, self.log_path))

    def sendline(self, text):
        self.child.sendline(text)

    def send(self, text):
        self.child.send(text)


def walk(ctx, sess, steps, label=""):
    """按剧本逐项 expect/sendline。

    step 字段：anchor(必填)/send/optional/timeout(秒,乘 tscale)/raw(send 用 send 不换行)/desc。
    """
    for st in steps:
        anchor = st["anchor"]
        # optional（条件问项，如 TS=0 被钩子跳过）：缺省 6s 快速略过——
        # 问项若真被提出会在毫秒级出现；无该问项时不必长等。
        timeout = st.get("timeout", (6 if st.get("optional") else 90)) * ctx.tscale
        sess.expect(anchor, timeout, optional=st.get("optional", False))
        send = st.get("send", None)
        if send is not None:
            if st.get("raw"):
                sess.send(str(send))
            else:
                sess.sendline(str(send))


# ---------------------------------------------------------------------------
# 报告生成
# ---------------------------------------------------------------------------

def write_report(ctx, extra=None):
    """生成 markdown 报告 + JSON 结果。返回 (md_path, json_path)。"""
    ts = ctx.run_id
    json_path = os.path.join(ctx.artifacts, "results-%s.json" % ts)

    def check_summary(rows):
        n_pass = sum(1 for r in rows for c in r.checks if c.status == "pass")
        n_fail = sum(1 for r in rows for c in r.checks if c.status == "fail")
        n_warn = sum(1 for r in rows for c in r.checks if c.status == "warn")
        n_skip = sum(1 for r in rows for c in r.checks if c.status == "skip")
        return n_pass, n_fail, n_warn, n_skip

    total_hit = sum(r.anchor_hit for r in ctx.results)
    total_miss = sum(r.anchor_miss for r in ctx.results)

    doc = []
    doc.append("# deploy-suite 交互测试报告（v27 T-S3）")
    doc.append("")
    doc.append("> 运行标识 `%s` · 生成时间 %s · 框架 `tests/interactive/run-suite-tests.py`" %
               (ts, datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")))
    if extra:
        doc.append(">%s" % extra)
    doc.append("")
    doc.append("## 一、结论总览")
    doc.append("")
    doc.append("| 场景 | 结论 | 锚点命中/miss | 断言 P/F/W | 失败要点 |")
    doc.append("|---|---|---|---|---|")
    for r in ctx.results:
        fails = [c.name for c in r.checks if c.status == "fail"]
        doc.append("| %s %s | %s | %d/%d | %d/%d/%d | %s |" % (
            r.id, r.title, r.status, r.anchor_hit, r.anchor_miss,
            sum(1 for c in r.checks if c.status == "pass"),
            sum(1 for c in r.checks if c.status == "fail"),
            sum(1 for c in r.checks if c.status == "warn"),
            "; ".join(fails[:3]) + ("…" if len(fails) > 3 else "")))
    doc.append("")
    doc.append("**锚点命中统计**：命中 %d，miss %d（契约 §2 锚点文案逐字匹配；miss 即 FAIL）。" %
               (total_hit, total_miss))
    overall = "PASS"
    if any(r.status == "FAIL" for r in ctx.results):
        overall = "FAIL"
    elif any(r.status in ("SKIP", "WARN") for r in ctx.results):
        overall = "PARTIAL"
    doc.append("")
    doc.append("**总体结论**：%s（通过标准：参与场景全绿 + 锚点零 miss + 产物断言全过；SKIP 不计失败但如实标注）" % overall)
    doc.append("")

    doc.append("## 二、环境信息")
    doc.append("")
    rc, out, _ = sh("uname -srmo", timeout=20)
    doc.append("- 宿主：%s；docker %s" % (out.strip(),
               sh("docker version --format '{{.Server.Version}}'", timeout=30)[1].strip()))
    doc.append("- dind 镜像：%s；套件镜像：%s（来源 %s，ID %s）" %
               (DIND_IMAGE, ctx.suite_image or "未注入", ctx.suite_image_src or "—",
                ctx.suite_image_id or "—"))
    doc.append("- ts_token 挂载：%s（%s）" %
               ("是" if (ctx.dind and ctx.dind.token_mounted) else "否", TS_TOKEN_HOST))
    doc.append("- 超时系数：%.1f；--with-ts：%s" % (ctx.tscale, "开" if ctx.with_ts else "关（S4 SKIP）"))
    for n in ctx.run_notes:
        doc.append("- %s" % n)
    doc.append("- 复现命令：`python3 tests/interactive/run-suite-tests.py %s`" %
               (extra.split("复现:", 1)[1].strip() if extra and "复现:" in extra else
                " ".join(sys.argv[1:])))
    doc.append("")

    doc.append("## 三、场景 × 断言明细")
    doc.append("")
    for r in ctx.results:
        doc.append("### %s %s — %s" % (r.id, r.title, r.status))
        if r.status == "SKIP":
            doc.append("")
            doc.append("- SKIP 原因：%s" % r.skip_reason)
        doc.append("")
        if r.checks:
            doc.append("| 断言/事件 | 类别 | 结果 | 说明 |")
            doc.append("|---|---|---|---|")
            for c in r.checks:
                if c.name == "note":
                    doc.append("| note | note | — | %s |" % c.detail.replace("|", "\\|"))
                    continue
                doc.append("| %s | %s | %s | %s |" % (
                    c.name.replace("|", "\\|"), c.kind, c.status,
                    c.detail.replace("|", "\\|")[:220]))
        doc.append("")
        if r.logs:
            doc.append("交互日志：")
            for p in r.logs:
                doc.append("- `%s`" % p)
            doc.append("")

    doc.append("## 四、失败明细与修复建议")
    doc.append("")
    any_fail = False
    for r in ctx.results:
        for c in r.checks:
            if c.status == "fail":
                any_fail = True
                doc.append("- **%s %s** `%s`：%s" % (r.id, r.title, c.name, c.detail[:400]))
    if not any_fail:
        doc.append("（无失败项）")
    doc.append("")

    md = "\n".join(doc) + "\n"
    os.makedirs(ctx.artifacts, exist_ok=True)
    with open(json_path, "w", encoding="utf-8") as fh:
        json.dump({
            "run_id": ts, "overall": overall,
            "suite_image": ctx.suite_image, "suite_image_src": ctx.suite_image_src,
            "results": [{
                "id": r.id, "title": r.title, "status": r.status,
                "skip_reason": r.skip_reason,
                "anchor_hit": r.anchor_hit, "anchor_miss": r.anchor_miss,
                "checks": [c.as_dict() for c in r.checks],
                "logs": r.logs,
            } for r in ctx.results],
        }, fh, ensure_ascii=False, indent=2)
    md_path = json_path.replace("results-", "report-").replace(".json", ".md")
    with open(md_path, "w", encoding="utf-8") as fh:
        fh.write(md)
    return md_path, json_path


def copy_report_to_repo(ctx, md_path, repo_reports_dir):
    """把 artifacts 报告落为仓库报告 交互测试报告-<ts>.md，返回仓库内路径。"""
    os.makedirs(repo_reports_dir, exist_ok=True)
    dest = os.path.join(repo_reports_dir, "交互测试报告-%s.md" % ctx.run_id)
    with open(md_path, "r", encoding="utf-8") as src, \
         open(dest, "w", encoding="utf-8") as dst:
        dst.write(src.read())
    return dest
