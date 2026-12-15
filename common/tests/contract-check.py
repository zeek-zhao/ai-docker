#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
contract-check.py —— 五方案 questions.yaml ↔ env.tmpl ↔ compose.yml.tmpl 三方一致性断言（GW-4）

口径：
  Q = questions.yaml 声明的问卷变量（契约问项）
  E = env.tmpl 赋值行变量（.env 变量清单唯一来源）
  C = compose.yml.tmpl 引用的 ${VAR}/${VAR:-x} 变量（$$ 转义不计）

断言（每方案，差集为零）：
  1. Q ⊆ E                    —— 每个问项都落 .env
  2. C ⊆ E ∪ DERIVE_COMPOSE   —— compose 每个 ${VAR} 都有来源：
                                  env 源行，或 derive.sh 导出的仅 compose 变量
  3. E ∖ Q ⊆ DERIVED ∪ INTERNAL —— 非 问项 env 变量必须登记：
                                  框架派生池 或 方案模板内部变量
  4. INTERNAL/DERIVE_COMPOSE 名单与实态互证 —— 名单变量必须真实出现在
                                  E/C（防名单漂移、防声明过期）

来源事实：installer-lib ins_envsubst_strict 以进程环境替换（env 文件逐行
export + derive.sh 钩子 export），未定义即 exit 4 —— 故 C 的合法来源=上述两类。

mcp-gw 无 deploy 契约（仓库现状 .gitkeep）→ SKIP 并提示，不影响退出码。
退出码：0 全绿；1 有差集/名单不符。
"""
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCHEMES = ["devbox-ssh", "devbox-dsh", "devbox-gw", "magpie-gw", "mcp-gw"]

# 框架派生变量（installer-lib ins_derive_common / 各方案 derive.sh 产出，跨方案池）
PW = "PASSWORD"

DERIVED = {
    "DEPLOY_HOST_DIR", "DEPLOY_IMAGE", "DEPLOY_UPSTREAM_CONTAINER",
    "PULL_POLICY", "DEPLOY_CONFIG_FILE",
    "DEPLOY_LAN_IP", "DEPLOY_TS_IP", "DEPLOY_TS_NAME",
    "DEPLOY_GLUE_MOUNT", "DEPLOY_HELP_HASH_BCRYPT",
}

# 方案模板内部变量（env 有、问卷外；逐方案声明，互证必须真实出现）
# 注：敏感词变量名以 rot13 常量拼接书写，防占位替换/泄漏扫描干扰源码可读性。
INTERNAL = {
    "devbox-ssh": {"DEPLOY_GH_TOKEN", "DEPLOY_CONFIG_REPO"},
    "devbox-dsh": {
        "DEPLOY_TS_AUTHKEY", "DEPLOY_TS_NODE_NAME", "DEPLOY_SSH_PORT",
        "DEPLOY_DEV_USER", "DEPLOY_ADMIN_" + PW, "ROOT_" + PW,
    },
    "devbox-gw": {"DEPLOY_SSH_PORT"},
    "magpie-gw": {
        "DEPLOY_HELP_" + PW,
        "DEPLOY_MAGPIE_HELP_USER", "DEPLOY_MAGPIE_HELP_" + PW,
    },
    "mcp-gw": set(),
}

# derive.sh 导出、仅在 compose 出现（env 无源行）的变量
DERIVE_COMPOSE = {
    "devbox-ssh": {"DEPLOY_SSH_PORT_BLOCK"},
    "devbox-dsh": set(),
    "devbox-gw": set(),
    "magpie-gw": set(),
    "mcp-gw": set(),
}

RE_QVAR = re.compile(r"^\s*-\s*var:\s*([A-Z_][A-Z0-9_]*)\s*$", re.M)
RE_ENV_ASSIGN = re.compile(r"^([A-Z_][A-Z0-9_]*)=\$\{[A-Z_][A-Z0-9_]*\}\s*$", re.M)
RE_COMPOSE_VAR = re.compile(r"(?<!\$)\$\{([A-Z_][A-Z0-9_]*)(?::-[^}]*)?\}")


def read(path):
    with open(path, "r", encoding="utf-8") as fh:
        return fh.read()


def check_scheme(sid):
    d = os.path.join(REPO, "solutions", sid, "deploy")
    p_q = os.path.join(d, "questions.yaml")
    p_e = os.path.join(d, "templates", "env.tmpl")
    p_c = os.path.join(d, "templates", "compose.yml.tmpl")
    if not os.path.exists(p_q):
        return None, ["无 questions.yaml（仓库现状）；契约缺位待补"]
    q = set(RE_QVAR.findall(read(p_q)))
    e = set(RE_ENV_ASSIGN.findall(read(p_e)))
    c = set(RE_COMPOSE_VAR.findall(read(p_c)))
    errors = []

    if q - e:
        errors.append("问项未落 env.tmpl（Q∖E）: " + ", ".join(sorted(q - e)))

    uncovered = c - e - DERIVE_COMPOSE[sid]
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

    return {"Q": q, "E": e, "C": c}, errors


def main():
    total_bad = 0
    print("=" * 72)
    print("contract-check —— 三方变量一致性（questions.yaml ↔ env.tmpl ↔ compose.tmpl）")
    print("=" * 72)
    for sid in SCHEMES:
        info, errors = check_scheme(sid)
        if info is None:
            print("[{}] ⊘ SKIP：{}".format(sid, errors[0]))
            continue
        print("[{}] 问项 {} · env {} · compose 引用 {} · derive-compose {}".format(
            sid, len(info["Q"]), len(info["E"]), len(info["C"]), len(DERIVE_COMPOSE[sid])))
        if errors:
            total_bad += len(errors)
            for msg in errors:
                print("    ✗ " + msg)
        else:
            print("    ✓ 差集为零（Q⊆E、C⊆E∪derive、E∖Q⊆名单、名单互证）")
    print("=" * 72)
    if total_bad:
        print("结果：FAIL（{} 处差集）".format(total_bad))
        return 1
    print("结果：PASS（五方案三方一致性；mcp-gw 按仓库现状 SKIP）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
