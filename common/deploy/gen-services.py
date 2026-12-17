#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""gen-services.py —— services.yaml 派生器（v24 SV-3 · 决议 D，改造方案 §2#4）

安装时由 installer 调用，从三份输入派生 <部署目录>/services.yaml：
  1) solutions/<方案>/deploy/questions.yaml —— 服务端口问卷答案（.env 生效值优先）
  2) solutions/<方案>/deploy/compose.tmpl —— compose 服务清单与容器名映射
  3) mcp-gw config.yaml instances —— 服务类型×实例展开（mcpgw 服务 instances 段）

产物 services.yaml 供三类消费方：
  * selftest-lib.sh（SV-2）：st_load_services 第一优先级输入，tests 逐字引用
  * bin/svc + bin/lib.sh（SV-3）：svc status/test/logs/help 的服务清单与元数据
  * 运维人工：服务→容器/端口/用例/分级一页速查

用法：
  gen-services.py <compose.tmpl> <questions.yaml> [--solution <ID>] [--out <路径>]
                  [--env-file <部署.env>] [--config <方案 config.yaml>]
  gen-services.py --check <services.yaml>          # 仅校验 YAML 语法后退出

依赖：python3 + PyYAML（部署侧已由 selftest-lib 同款依赖覆盖）。
"""
import argparse
import json
import os
import re
import sys

try:
    import yaml
except ImportError:
    sys.stderr.write("gen-services.py 需要 PyYAML（pip install pyyaml）\n")
    sys.exit(1)


# ---- svc 规范服务名（compose 名 → svc 名）：svc 面向用户，compose 保留原名 ----
SVC_NAME_MAP = {"gw": "gateway", "devbox": "dsh", "mcp-gw": "mcpgw"}


def _load_yaml(path):
    with open(path, "r", encoding="utf-8") as f:
        return yaml.safe_load(f) or {}


def _load_env(path):
    """部署 .env 直读为 dict（不 shell 展开，与 svc-lib svc_env_val 同款口径）。"""
    env = {}
    if not path or not os.path.isfile(path):
        return env
    pat = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)=(.*)$")
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            m = pat.match(line)
            if not m:
                continue
            v = m.group(2).strip()
            if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
                v = v[1:-1]
            env[m.group(1)] = v
    return env


def _subst(val, env):
    """${VAR} 占位用 .env 生效值替换；无对应值时保留原文。"""
    if not isinstance(val, str):
        return val

    def rep(m):
        return env.get(m.group(1), m.group(0))

    return re.sub(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}", rep, val)


def _env_default(env, key, fallback):
    v = env.get(key)
    return v if v not in (None, "") else fallback


def _port_of(val, env):
    """端口整数化：失败/未设 → None。"""
    v = _subst(val, env)
    try:
        return int(str(v).split("/")[0].strip())
    except (ValueError, AttributeError):
        return None


_CN_TMPL_RE = re.compile(r"^\$\{([A-Za-z_][A-Za-z0-9_]*)(?::-([^}]*))?\}$")


def _resolve_container(value, env):
    """v27.1 W2②：compose container_name 允许 ${VAR:-default} 形态（W2① 参数化），
    services.yaml 必须落解析后的真实容器名（env 生效值优先，缺省回落 default）；
    落字面量会让 svc status inspect 与项目守卫按错误名字反查而静默失效。"""
    s = str(value).strip()
    m = _CN_TMPL_RE.match(s)
    if not m:
        return value
    var, default = m.group(1), m.group(2) or ""
    v = str(env.get(var) or "").strip()
    return v or default


def _parse_compose(text):
    """compose.tmpl 摘要：服务名 → {container, ports, healthcheck_url, depends}。"""
    doc = _parse_yaml_lenient(text)
    svcs = {}
    for name, s in (doc.get("services") or {}).items():
        if not isinstance(s, dict):
            continue
        # GW-6 真机批次补齐：container_name 优先（standalone 渲染产物显式固定名，
        #   如 devbox-gw；svc status inspect 依赖真实容器名而非 compose 服务名）
        container = s.get("container_name") or name
        for n in s.get("networks") or []:
            if isinstance(n, dict) and n.get("aliases"):
                container = n["aliases"][0]
                break
        ports = []
        for p in s.get("ports") or []:
            if isinstance(p, dict):
                p = "%s:%s" % (p.get("published", p.get("target", "")), p.get("target", ""))
            ports.append(str(p))
        hc = ""
        t = (s.get("healthcheck") or {}).get("test")
        if isinstance(t, list) and t:
            hc = " ".join(str(x) for x in t)
        elif isinstance(t, str):
            hc = t
        svcs[name] = {
            "container": container,
            "ports": ports,
            "healthcheck_url": hc,
        }
    return svcs


def _parse_yaml_lenient(text):
    """compose.tmpl 宽松解析：保留 ${VAR} 原文（.env 生效值替换留给 _subst/_port_of）。
    ①整行仅占位符的行（如 ${DEPLOY_..._BLOCK} derive 注入块）转注释后重试；
    ②仍失败才中性替换全部占位（仅保结构，端口/探针细节丢弃）。"""
    try:
        return yaml.safe_load(text) or {}
    except Exception:
        pass
    try:
        t = re.sub(r"(?m)^(\s*)\$\{[^}]*\}\s*$", r"\1# svc-lenient-line", text)
        doc = yaml.safe_load(t)
        if isinstance(doc, dict) and doc.get("services"):
            return doc
    except Exception:
        pass
    try:
        t = re.sub(r"\$\{[^}]*\}", "SVCSUB", text)
        doc = yaml.safe_load(t)
        return doc if isinstance(doc, dict) and doc.get("services") else {"services": {}}
    except Exception:
        return {"services": {}}


def _health_probe(hc_url, env, gw_scheme="http"):
    """healthcheck URL → (tests 列表, 是否显式 tcp)。selftest-lib 用例 schema：
    http={type,port,path,expect_status,level} / tcp={type,port,level}。
    分级 C-2：healthcheck 为容器内口径 → level L1（L2 用例由方案 tests 显式引用网关路由）。"""
    u = _subst(hc_url or "", env).strip()
    if not u:
        return [], False
    m = re.match(r"^(https?)://[^/]+:(\d+)(/[^\s'\"]*)?$", u)
    if m:
        scheme, port, path = m.group(1), int(m.group(2)), m.group(3) or "/"
        if "/health" in path:
            # GW-6 真机批次补齐：scheme 透传（selftest-lib case schema 原生支持；
            #   网关面为自签 https，http 口径探针会被 TLS 监听答 400 误报 FAIL）
            return [{"type": "http", "port": port, "path": path,
                     "expect_status": 200, "id": "healthz", "level": "L1",
                     "scheme": scheme}], False
    if "curl" in u:
        m2 = re.search(r"(https?)://[^/:]+:(\d+)(/[^\s'\"]*)", u)
        if m2 and "/health" in m2.group(3):
            return [{"type": "http", "port": int(m2.group(2)), "path": m2.group(3),
                     "expect_status": 200, "id": "healthz", "level": "L1",
                     "scheme": m2.group(1)}], False
    m3 = re.search(r":(\d+)\b", u)
    if m3:
        return [{"type": "tcp", "port": int(m3.group(1)), "id": "tcp-listen",
                 "level": "L1"}], True
    # compose 运行时缺省端口（healthcheck 内 ${VAR:-8443} 形态）→ tcp 兜底
    # GW-6 修复：VAR 若为 WEB_PORT 等问卷端口（env 生效值在场），优先取生效值，缺省数字仅兜底
    m4 = re.search(r"\$\{([A-Za-z_]+):-(\d+)\}", u)
    if m4:
        _var, _fb = m4.group(1), m4.group(2)
        _eff = (env or {}).get(f"DEPLOY_{_var}") or (env or {}).get(_var)
        _port = _eff if _eff and str(_eff).isdigit() else _fb
        return [{"type": "tcp", "port": int(_port), "id": "tcp-listen",
                 "level": "L1"}], True
    return [], False


def derive_services(compose_path, questions_path, solution, env, config_path=None):
    """派生 services dict（gen-services 核心逻辑，独立函数便于测试）。"""
    q = _load_yaml(questions_path)
    questions = q.get("questions") or []
    qmap = {qq.get("id"): qq for qq in questions if isinstance(qq, dict)}

    with open(compose_path, "r", encoding="utf-8") as f:
        compose = _parse_compose(f.read())

    services = {}

    def default_for(qid, fb):
        qq = qmap.get(qid) or {}
        return _env_default(env, qq.get("env") or qid.upper(), fb)

    gw_port = default_for("gw_port", "3443")
    gw_scheme = default_for("gw_scheme", "http")

    for cname, c in compose.items():
        svc = SVC_NAME_MAP.get(cname, cname)
        pub_port = None
        for p in c["ports"]:
            seg = p.split(":")
            if len(seg) >= 2:
                pub_port = _port_of(seg[-2], env)
                if pub_port:
                    break
        tests, tcp_explicit = _health_probe(c["healthcheck_url"], env, gw_scheme=str(gw_scheme))
        level = "L1"  # C-2 分级：L1=容器内直探（默认面）；mcpgw 网关路由面单独覆为 L2
        real_container = _resolve_container(c["container"], env)
        entry = {
            "container": real_container,
            "port": pub_port,
            "compose": cname,
            "level": level,
            "help": "compose 服务 %s（%s）" % (cname, real_container),
            "tests": tests,
        }
        services[svc] = entry

    # magpie-gw hub：expose-only 端口（无发布映射），tcp L1 显式
    if solution == "magpie-gw" and "hub" not in services:
        hub_port = _port_of(_env_default(env, "DEPLOY_HUB_PORT", "3425"), env)
        services["hub"] = {
            "container": "magpie-gw",
            "port": None,
            "compose": None,
            "level": "L1",
            "help": "magpie hub（expose-only，客户端直连）",
            "tests": [{"type": "tcp", "port": hub_port}] if hub_port else [],
        }

    # mcp-gw：config.yaml 服务类型×实例展开 → mcpgw 服务 instances 段
    if solution == "mcp-gw":
        insts = []
        if config_path and os.path.isfile(config_path):
            try:
                cfg = _load_yaml(config_path)
                cfg_svcs = cfg.get("config", cfg).get("services") or {}
                items = cfg_svcs.items() if isinstance(cfg_svcs, dict) \
                    else ((t.get("name") or t.get("type", "svc"), t) for t in cfg_svcs)
                for tname, t in items:
                    if not isinstance(t, dict):
                        continue
                    for i in (t.get("instances") or []):
                        if not isinstance(i, dict):
                            continue
                        ep = i.get("endpoint") or {}
                        route = ep.get("route") or i.get("route") or i.get("path") or ""
                        iport = ep.get("port", i.get("port"))
                        insts.append({
                            "id": "%s-%s" % (tname, i.get("id", i.get("name", "i"))),
                            "port": iport,
                            "route": route,
                            # SV-2 同款口径：实例级 http 用例（容器内端口+路由路径）
                            "tests": [{"type": "http", "port": iport, "path": route,
                                       "expect_status": 200, "level": "L1"}] if (iport and route) else [],
                        })
            except Exception:
                insts = []
        listen = _port_of(_env_default(env, "DEPLOY_LISTEN_PORT", "8888"), env)
        mcpgw = services.get("mcpgw") or {}
        mcpgw.update({
            "container": mcpgw.get("container") or "mcp-gw",
            "port": listen or mcpgw.get("port"),
            "compose": mcpgw.get("compose") or "mcp-gw",
            "level": mcpgw.get("level") or "L2",  # C-2：mcpgw 探针走网关路由面（L2 深探）
            "instances": insts,
            "help": "MCP 网关（%d 个上游实例；svc test 逐实例 JSON-RPC initialize 探针）" % len(insts),
            "tests": mcpgw.get("tests") or [{"type": "http", "id": "gateway-healthz",
                                             "port": listen or 8888, "path": "/healthz",
                                             "expect_status": 200, "level": "L1"}],
        })
        services["mcpgw"] = mcpgw

    return services


def build_doc(services, solution, project=""):
    """组装顶层文档（meta + services）。project=v27.1 W2②：compose 项目名落 meta，
    供 svc-lib svc_project 消费——服务动作 -p 与部署项目严格同源，防误指现役栈。"""
    meta = {
        "generator": "installer-gen-services（v24 SV-3）",
        "solution": solution,
        "generated": True,
    }
    if project:
        meta["project"] = project
    return {"meta": meta, "services": services}


def main(argv=None):
    ap = argparse.ArgumentParser(description="services.yaml 派生器（v24 SV-3）")
    ap.add_argument("compose", nargs="?", help="compose.tmpl 路径")
    ap.add_argument("questions", nargs="?", help="questions.yaml 路径")
    ap.add_argument("--solution", default="", help="方案 ID（magpie-gw/mcp-gw 特判）")
    ap.add_argument("--out", default="services.yaml", help="输出路径（默认 ./services.yaml）")
    ap.add_argument("--env-file", default="", help="部署 .env（生效值优先于问卷默认）")
    ap.add_argument("--config", default="", help="方案 config.yaml（mcp-gw instances 展开）")
    ap.add_argument("--project", default="",
                    help="compose 项目名（v27.1 W2②：落 services.yaml meta.project；"
                         "缺省回落 env DEPLOY_COMPOSE_PROJECT/DEPLOY_CONTAINER_NAME）")
    ap.add_argument("--check", metavar="YAML", help="仅校验既有 services.yaml 语法")
    a = ap.parse_args(argv)

    if a.check:
        _load_yaml(a.check)
        print("OK %s" % a.check)
        return 0

    if not a.compose or not a.questions:
        ap.error("需要 <compose.tmpl> <questions.yaml>（或 --check）")
    if not os.path.isfile(a.compose):
        sys.stderr.write("compose 模板不存在：%s\n" % a.compose)
        return 1
    if not os.path.isfile(a.questions):
        sys.stderr.write("questions.yaml 不存在：%s\n" % a.questions)
        return 1

    env = _load_env(a.env_file)
    # v27.1 W2②：项目名派生序 --project > .env DEPLOY_COMPOSE_PROJECT > DEPLOY_CONTAINER_NAME
    project = (a.project or env.get("DEPLOY_COMPOSE_PROJECT")
               or env.get("DEPLOY_CONTAINER_NAME") or "").strip()
    services = derive_services(a.compose, a.questions, a.solution, env,
                               config_path=a.config or None)
    doc = build_doc(services, a.solution, project)

    out_dir = os.path.dirname(os.path.abspath(a.out))
    os.makedirs(out_dir, exist_ok=True)
    with open(a.out, "w", encoding="utf-8") as f:
        f.write("# 本文件由安装器 gen-services.py 派生（v24 SV-3）——请勿手改，重跑安装器再生成。\n")
        yaml.safe_dump(doc, f, sort_keys=False, allow_unicode=True)
    os.chmod(a.out, 0o644)
    print("已生成 %s（%d 个服务）" % (a.out, len(services)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
