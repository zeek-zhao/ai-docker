#!/usr/bin/env bash
# validate-config.sh —— devbox-ssh 唯一配置源深度校验（v20-AC；拉取/推送前强制执行）
# 用法：validate-config.sh <devbox-ssh-config.yaml 路径>
# 校验不过 exit 1（输出 [FAIL] 清单）；通过 exit 0（输出 [PASS] 摘要）。
# 口径（v20-AC 批示）：从备份仓拉取的配置**必须校验通过才允许使用**。
set -euo pipefail
CFG="${1:?用法: validate-config.sh <yaml>}"
[ -f "$CFG" ] || { echo "[FAIL] 文件不存在: $CFG"; exit 1; }
python3 - "$CFG" <<'PYEOF'
import sys, re, yaml

path = sys.argv[1]
fails = []
try:
    doc = yaml.safe_load(open(path))
except Exception as e:
    print("[FAIL] YAML 解析失败：%s" % e); sys.exit(1)
if not isinstance(doc, dict):
    print("[FAIL] 顶层必须为映射"); sys.exit(1)

# ── 三层结构 ──
for sec in ("meta", "config", "credentials", "generated"):
    if not isinstance(doc.get(sec), dict):
        fails.append("缺少层级 %s（须为映射）" % sec)
if fails:
    print("\n".join("[FAIL] " + f for f in fails)); sys.exit(1)

cfg = doc["config"]; cred = doc["credentials"]; gen = doc["generated"]; meta = doc["meta"]

# ── meta 元数据 ──
for k in ("host", "generated", "schema"):
    if not meta.get(k): fails.append("meta.%s 缺失" % k)
if str(meta.get("schema", "")) != "1":
    fails.append("meta.schema 必须为 1（当前：%s）——拒绝处理异构配置" % meta.get("schema"))

# ── config 必填/值域 ──
ports = cfg.get("ports", {})
for k in ("web", "ssh", "ttyd", "fileshare", "sysview"):
    v = ports.get(k)
    if not v: fails.append("config.ports.%s 缺失" % k)
    elif k != "ssh":
        try:
            n = int(v)
            if not (1 <= n <= 65535): fails.append("config.ports.%s 端口越界: %s" % (k, v))
        except Exception:
            fails.append("config.ports.%s 非端口: %s" % (k, v))
ssh_v = str(ports.get("ssh", ""))
if ssh_v and not re.match(r'^([0-9.]+:)?[0-9]+$', ssh_v):
    fails.append("config.ports.ssh 格式应为 [host:]port（当前 %s）" % ssh_v)
entries = cfg.get("entries", {})
for k, v in entries.items():
    if str(v) not in ("0", "1", "true", "false"):
        fails.append("config.entries.%s 必须为 0/1（当前 %r）" % (k, v))
for k in ("lan_ip",):
    if not cfg.get(k): fails.append("config.%s 缺失" % k)
lan = str(cfg.get("lan_ip", ""))
if lan and not re.match(r'^\d+\.\d+\.\d+\.\d+$', lan):
    fails.append("config.lan_ip 非合法 IPv4：%s" % lan)
bk = cfg.get("backup", {})
for k in ("repo", "dir", "branch"):
    if not bk.get(k): fails.append("config.backup.%s 缺失" % k)

# ── credentials 必填（ts_authkey 可为空 = 非交互上线，但需显式标记）──
for k in ("dev_password", "root_password", "magpie_web_key"):
    v = str(cred.get(k, "") or "")
    if not v: fails.append("credentials.%s 缺失" % k)
    elif len(v) < 8: fails.append("credentials.%s 过短（<8）" % k)
    elif v.lower() in ("changeme", "password", "123456"):
        fails.append("credentials.%s 为已知弱默认值，禁止上线" % k)
for k in ("magpie_gateway_key",):
    if str(cred.get(k, "") or "").strip() in ("", "sk-changeme"):
        fails.append("credentials.%s 缺失/占位（网关鉴权必须实配）" % k)

# ── 敏感占位残留（防模板未填直推备份仓）──
raw = open(path).read()
for pat in ("changeme", "CHANGE-ME", "tskey-auth-xxxx", "sk-changeme"):
    if re.search(r'^\s*\S*%s' % re.escape(pat), raw, re.M) and pat in ("changeme", "tskey-auth-xxxx", "sk-changeme"):
        # 仅当出现在 credentials/config 值位置才报（注释允许）
        for line in raw.splitlines():
            ls = line.strip()
            if pat in ls and not ls.startswith("#") and re.match(r'^[A-Za-z_]', ls.split(":", 1)[0] if ":" in ls else ls):
                if re.search(r':\s*"?%s' % re.escape(pat), line):
                    fails.append("敏感占位残留：%s" % pat)
                break

# ── generated 结构（允许为空值，但段必须存在且为映射）──
for sub in ("build", "tailscale", "urls", "images_resolved"):
    if not isinstance(gen.get(sub), dict):
        fails.append("generated.%s 缺失（须为映射）" % sub)

if fails:
    print("\n".join("[FAIL] " + f for f in fails))
    print("== 结果: 不合规（%d 项）" % len(fails))
    sys.exit(1)
print("[PASS] 结构/必填/值域/占位/层级 全部通过：%s" % path)
PYEOF
