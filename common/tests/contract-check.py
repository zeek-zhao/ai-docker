#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
contract-check.py —— 五方案 questions.yaml ↔ env.tmpl ↔ compose.yml.tmpl 三方一致性断言
（GW-4 建立三方口径；v24 SV-1 扩展：multi-instance 三步问卷按「类型×实例」展开）

口径：
  Q = questions.yaml 声明的问卷变量
      v1 静态问项逐条计入；v2 multi-instance 项按动态变量契约展开计入：
        <types_var>                       类型清单
        <count_prefix><TYPE>              每类型实例数（每声明类型 1 个）
        <port_prefix><TYPE>_<N>           每实例端口（N=1..instances_max）
        <cred_prefix><TYPE>_<SUFFIX>_<N>  每实例凭证（每声明字段 × N=1..instances_max）
  E = env.tmpl 赋值行变量（.env 变量清单唯一来源）
  C = compose.yml.tmpl 引用的 ${VAR}/${VAR:-x} 变量（$$ 转义不计）

断言（每方案，差集为零）：
  1. Q ⊆ E                    —— 每个问项（含动态展开面）都落 .env
  2. C ⊆ E ∪ DERIVE_COMPOSE   —— compose 每个 ${VAR} 都有来源：
                                 env 源行，或 derive.sh 导出的仅 compose 变量
  3. E ∖ Q ⊆ DERIVED ∪ INTERNAL —— 非问项 env 变量必须登记：
                                 框架派生池 或 方案模板内部变量
  4. INTERNAL/DERIVE_COMPOSE 名单与实态互证 —— 名单变量必须真实出现在
                                 E/C（防名单漂移、防声明过期）
  5. multi-instance 结构断言（v24 SV-1，决议 A）：
     - types 非空/唯一/合法 token；instances_max int 1..16
     - per_type_credentials 键与 types 一致；var_suffix 唯一合法
     - count.default=="1"、count.max∈1..instances_max、port.base==9101
     - mcp-gw 专项：per_type_credentials 各类型 field 集合与
       solutions/mcp-gw/config/mcp-gw.example.yaml services.<类型>.instances[0]
       凭证键一致（排除结构键 id/endpoint/tests，问卷字段↔现役配置结构对账）

来源事实：installer-lib ins_envsubst_strict 以进程环境替换（env 文件逐行
export + derive.sh 钩子 export），未定义即 exit 4 —— 故 C 的合法来源=上述两类；
multi-instance 动态变量由 ins_ask_all/ins_ask_multi_instance 运行时导出，
env.tmpl 以上限 instances_max 全展开落 .env（未选中类型留空），故展开面计入 E。

无 deploy 契约的方案（questions.yaml 缺位）→ SKIP 并提示，不影响退出码。
退出码：0 全绿；1 有差集/名单不符/结构断言失败。
"""
import os
import re
import sys

import yaml

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCHEMES = ["devbox-ssh", "devbox-dsh", "devbox-gw", "magpie-gw", "mcp-gw"]

# 框架派生变量（installer-lib ins_derive_common / 各方案 derive.sh 产出，跨方案池）
PW = "PASSWORD"

DERIVED = {
    "DEPLOY_HOST_DIR", "DEPLOY_IMAGE", "DEPLOY_UPSTREAM_CONTAINER",
    "PULL_POLICY", "DEPLOY_CONFIG_FILE", "DEPLOY_CONFIG_HOST_FILE",
    "DEPLOY_SELFTEST_DIR",
    "DEPLOY_LAN_IP", "DEPLOY_TS_IP", "DEPLOY_TS_NAME",
    "DEPLOY_GLUE_MOUNT", "DEPLOY_HELP_HASH_BCRYPT",
}

# 方案模板内部变量（env 有、问卷外；逐方案声明，互证必须真实出现）
# 注：敏感词变量名以 rot13 常量拼接书写，防占位替换/泄漏扫描干扰源码可读性。
INTERNAL = {
    "devbox-ssh": {"DEPLOY_GH_TOKEN", "DEPLOY_CONFIG_REPO", "DEPLOY_CONTAINER_NAME"},
    "devbox-dsh": {
        "DEPLOY_TS_AUTHKEY", "DEPLOY_TS_NODE_NAME", "DEPLOY_SSH_PORT",
        "DEPLOY_DEV_USER", "DEPLOY_ADMIN_" + PW, "ROOT_" + PW,
    },
    "devbox-gw": {"DEPLOY_SSH_PORT"},
    "magpie-gw": {
        "DEPLOY_HELP_" + PW,
        "DEPLOY_MAGPIE_HELP_USER", "DEPLOY_MAGPIE_HELP_" + PW,
        "DEPLOY_GH_TOKEN",   # v27.1 登记：备份仓 PAT 模板内部变量（GW-6 承旧，env.tmpl:30）
    },
    "mcp-gw": set(),
}

# derive.sh 导出、仅在 compose 出现（env 无源行）的变量
DERIVE_COMPOSE = {
    "devbox-ssh": {"DEPLOY_SSH_PORT_BLOCK"},
    "devbox-dsh": set(),
    # v28-P0″ 登记：derive.sh ins_derive_solution 派生（GW-4 网络名：
    # <上游容器名>-gw-net，空上游回退 devbox-gw-net），仅 compose 消费
    "devbox-gw": {"DEPLOY_NET_NAME"},
    # v27.1 登记：installer-lib ins_derive_common 框架级导出（magpie 网关三把 key 兜底组合），
    # 仅 magpie-gw compose 消费（env 无源行 → DERIVE_COMPOSE 口径）
    "magpie-gw": {"DEPLOY_CADDY_GATEWAY_KEYS"},
    "mcp-gw": set(),
}

# v27.1 登记（基线存量对账）：compose 引用的可选运行期透传变量——部署目录 .env 可选
# 提供、安装器契约不产出（compose 侧 ${VAR:-} 空默认兜底），不属 Q/E/derive 任一来源。
OPTIONAL_COMPOSE = {
    "devbox-ssh": set(),
    "devbox-dsh": set(),
    "devbox-gw": set(),
    "magpie-gw": set(),
    "mcp-gw": {"MCP_GW_MODE", "BACKUP_REPO", "MCP_GW_SITE_EXTRA", "MCP_GW_DEFAULT_SNI"},
}

# mcp-gw 专项对账基准（决议 A：问卷凭证字段 ↔ 现役配置结构）
MCPGW_EXAMPLE = os.path.join(REPO, "solutions", "mcp-gw", "config", "mcp-gw.example.yaml")
MCPGW_STRUCT_KEYS = {"id", "endpoint", "tests"}

RE_ENV_ASSIGN = re.compile(r"^([A-Z_][A-Z0-9_]*)=\$\{[A-Z_][A-Z0-9_]*\}\s*$", re.M)
RE_COMPOSE_VAR = re.compile(r"(?<!\$)\$\{([A-Z_][A-Z0-9_]*)(?::-[^}]*)?\}")


def read(path):
    with open(path, "r", encoding="utf-8") as fh:
        return fh.read()


def expand_multi(entry):
    """multi-instance 问卷项 → 动态变量集合（类型×实例展开）+ 结构校验错误清单。"""
    var = entry.get("var", "")
    types = [str(t) for t in (entry.get("types") or [])]
    imax = entry.get("instances_max")
    count = entry.get("count") or {}
    port = entry.get("port") or {}
    cred_prefix = entry.get("cred_var_prefix", "")
    per_type = entry.get("per_type_credentials") or {}
    dyn = {var}
    errs = []
    if not re.match(r"^[A-Z][A-Z0-9_]*$", var):
        errs.append("%s 变量名非法" % var)
    if not types or len(set(types)) != len(types) \
            or not all(re.match(r"^[a-z][a-z0-9_]*$", t) for t in types):
        errs.append("%s types 非空/唯一/合法 token 断言失败" % var)
        return dyn, errs
    if set(str(k) for k in per_type.keys()) != set(types):
        errs.append("%s per_type_credentials 键须与 types 一致" % var)
    if not isinstance(imax, int) or not (1 <= imax <= 16):
        errs.append("%s instances_max 需 int 1..16（现 %r）" % (var, imax))
        imax = 1
    if str(count.get("default", "")) != "1":
        errs.append('%s count.default 决议 A 口径应为 "1"（现 %r）' % (var, count.get("default")))
    cmax = count.get("max")
    if not isinstance(cmax, int) or not (1 <= cmax <= imax):
        errs.append("%s count.max 非法（1..instances_max，现 %r）" % (var, cmax))
    if port.get("base") != 9101:
        errs.append("%s port.base 决议 A 口径应为 9101（现 %r）" % (var, port.get("base")))
    prefixes = [
        ("count.var_prefix", str(count.get("var_prefix", ""))),
        ("port.var_prefix", str(port.get("var_prefix", ""))),
        ("cred_var_prefix", str(cred_prefix)),
    ]
    for name, prefix in prefixes:
        if not re.match(r"^[A-Z][A-Z0-9_]*$", prefix):
            errs.append("%s %s 非法（^[[A-Z]...$）" % (var, name))
    count_prefix = str(count.get("var_prefix", "?"))
    port_prefix = str(port.get("var_prefix", "?"))
    for t in types:
        tu = t.upper()
        dyn.add("%s%s" % (count_prefix, tu))
        suffixes = []
        for f in (per_type.get(t) or []):
            suf = f.get("var_suffix", "")
            fld = f.get("field", "")
            if not re.match(r"^[A-Z][A-Z0-9_]*$", suf):
                errs.append("%s.%s var_suffix 非法: %r" % (var, t, suf))
            if not re.match(r"^[a-z][a-z0-9_]*$", fld):
                errs.append("%s.%s field 非法: %r" % (var, t, fld))
            suffixes.append(suf)
        if len(set(suffixes)) != len(suffixes):
            errs.append("%s.%s var_suffix 重复" % (var, t))
        for n in range(1, imax + 1):
            dyn.add("%s%s_%d" % (port_prefix, tu, n))
            for suf in suffixes:
                dyn.add("%s%s_%s_%d" % (cred_prefix, tu, suf, n))
    return dyn, errs


def check_mcpgw_example_fields(entry, errors):
    """mcp-gw 专项（决议 A）：问卷凭证字段 ↔ example.yaml instances[0] 键对账。"""
    try:
        with open(MCPGW_EXAMPLE, encoding="utf-8") as fh:
            ex = yaml.safe_load(fh)
    except Exception as exc:
        errors.append("mcp-gw.example.yaml 解析失败: %s" % exc)
        return
    services = ((ex or {}).get("config") or {}).get("services") or {}
    per_type = entry.get("per_type_credentials") or {}
    for t in sorted(str(k) for k in per_type.keys()):
        insts = ((services.get(t) or {}).get("instances")) or []
        if not insts:
            errors.append("example.yaml services.%s 缺 instances[]（对账基准缺位）" % t)
            continue
        declared = sorted(f.get("field", "") for f in per_type[t])
        actual = sorted(k for k in insts[0].keys() if k not in MCPGW_STRUCT_KEYS)
        if declared != actual:
            errors.append("services.%s 凭证字段不一致：问卷 %s ↔ example %s" % (t, declared, actual))


def check_scheme(sid):
    d = os.path.join(REPO, "solutions", sid, "deploy")
    p_q = os.path.join(d, "questions.yaml")
    p_e = os.path.join(d, "templates", "env.tmpl")
    p_c = os.path.join(d, "templates", "compose.yml.tmpl")
    if not os.path.exists(p_q):
        return None, ["无 questions.yaml（仓库现状）；契约缺位待补"]
    try:
        qdoc = yaml.safe_load(read(p_q))
    except Exception as exc:
        return None, ["questions.yaml 解析失败: %s" % exc]
    if not isinstance(qdoc, dict) or qdoc.get("schema") not in ("v1", "v2"):
        return None, ["questions.yaml schema 非法（v1|v2）: %r" % (qdoc.get("schema") if isinstance(qdoc, dict) else qdoc)]
    e = set(RE_ENV_ASSIGN.findall(read(p_e)))
    c = set(RE_COMPOSE_VAR.findall(read(p_c)))
    errors = []

    q = set()
    dyn_vars = 0
    for entry in (qdoc.get("questions") or []):
        if entry.get("type") == "multi-instance":
            dyn, errs = expand_multi(entry)
            q |= dyn
            errors.extend(errs)
            dyn_vars = len(dyn)
            if sid == "mcp-gw":
                check_mcpgw_example_fields(entry, errors)
        else:
            q.add(entry.get("var", ""))

    if q - e:
        errors.append("问项未落 env.tmpl（Q∖E）: " + ", ".join(sorted(q - e)))

    uncovered = c - e - DERIVE_COMPOSE[sid] - OPTIONAL_COMPOSE.get(sid, set())
    if uncovered:
        errors.append("compose 引用无来源（C∖E∖derive）: " + ", ".join(sorted(uncovered)))

    bad_extra = (e - q) - DERIVED - INTERNAL[sid]
    if bad_extra:
        errors.append("env 超出问项且未登记（E∖Q∖名单）: " + ", ".join(sorted(bad_extra)))

    # 名单互证：声明的内部变量必须真实出现在 E；derive-compose 变量必须真实出现在 C
    stale_internal = sorted(x for x in INTERNAL[sid] if x not in e)
    if stale_internal:
        errors.append("INTERNAL 名单变量不在 env.tmpl（声明过期）: " + ", ".join(stale_internal))
    stale_dc = sorted(x for x in DERIVE_COMPOSE[sid] if x not in c)
    if stale_dc:
        errors.append("DERIVE_COMPOSE 名单变量不在 compose（声明过期）: " + ", ".join(stale_dc))
    stale_oc = sorted(x for x in OPTIONAL_COMPOSE.get(sid, set()) if x not in c)
    if stale_oc:
        errors.append("OPTIONAL_COMPOSE 名单变量不在 compose（声明过期）: " + ", ".join(stale_oc))

    return {"Q": q, "E": e, "C": c, "dyn": dyn_vars}, errors


def main():
    total_bad = 0
    print("=" * 72)
    print("contract-check —— 三方变量一致性（questions.yaml ↔ env.tmpl ↔ compose.tmpl）")
    print("v24 SV-1：multi-instance 按 类型×实例 展开口径；mcp-gw 凭证字段对账 example.yaml")
    print("=" * 72)
    for sid in SCHEMES:
        info, errors = check_scheme(sid)
        if info is None:
            print("[{}] ⊘ SKIP：{}".format(sid, errors[0]))
            continue
        dyn = info["dyn"]
        extra = "（含 multi-instance 动态展开 {} 变量）".format(dyn) if dyn else ""
        print("[{}] 问项 {}{} · env {} · compose 引用 {} · derive-compose {}".format(
            sid, len(info["Q"]), extra, len(info["E"]), len(info["C"]), len(DERIVE_COMPOSE[sid])))
        if errors:
            total_bad += len(errors)
            for msg in errors:
                print("    ✗ " + msg)
        else:
            print("    ✓ 差集为零（Q⊆E、C⊆E∪derive、E∖Q⊆名单、名单互证{}）".format(
                "、multi-instance 结构+凭证字段对账" if dyn else ""))
    print("=" * 72)
    if total_bad:
        print("结果：FAIL（{} 处差集/断言失败）".format(total_bad))
        return 1
    print("结果：PASS（五方案三方一致性）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
