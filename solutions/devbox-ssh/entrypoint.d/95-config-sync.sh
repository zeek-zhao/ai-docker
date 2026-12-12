#!/usr/bin/env bash
# 95-config-sync.sh —— 运行时回写唯一配置源 generated 段（v20-AC）
# 由 entrypoint.sh 在核心服务就绪后调度（幂等；值未变不落盘；原子写 tmp+mv）。
# 路径：容器内 /run/devbox/deploy-state/devbox-ssh-config.yaml（compose 目录挂载 rw，宿主=方案根同名文件）。
# 回写项：build 指纹（versions.json）/ tailscale（ipv4/hostname/suffix）/ urls 三入口。
config_sync() {
  local CFG="/run/devbox/deploy-state/devbox-ssh-config.yaml"
  [ -f "$CFG" ] && [ -w "$(dirname "$CFG")" ] || { log "[config-sync] 配置文件不可写，跳过回写"; return 0; }
  python3 - "$CFG" <<'PYEOF'
import sys, json, os, re, subprocess

p = sys.argv[1]
s = open(p).read()
changed = 0

def get(sec, key):
    cur = None
    for raw in s.splitlines():
        ln = re.sub(r'[ \t]+#.*$', '', raw)   # v20-AC：剥离行内注释
        mh = re.match(r'^([ \t]*)([A-Za-z_][\w-]*):[ \t]*$', ln)
        if mh:
            cur = mh.group(2); continue
        if cur == sec:
            mv = re.match(r'^[ \t]+' + re.escape(key) + r':[ \t]*"?([^"\n]*)"?', ln)
            if mv:
                return (mv.group(1) or "").strip()
    return ""

def setv(sec, key, val):
    global s, changed
    if not val or get(sec, key) == val:
        return
    pat = re.compile(r'(^%s:\n((?:[ \t]+.*\n)*?)([ \t]+)%s:[ \t]*)(?:"[^"]*"|\S)?' % (sec, key), re.M)
    new, n = pat.subn(lambda m: m.group(1) + key + ': "' + val + '"', s, count=1)
    if n:
        s = new
    else:
        ins = re.search(r'^%s:\n' % sec, s, re.M)
        if not ins:
            return
        s = s[:ins.end()] + '  %s: "%s"\n' % (key, val) + s[ins.end():]
    changed += 1

# build 指纹（versions.json）
try:
    d = json.load(open("/opt/devbox/versions.json"))
    for jk, ck in (("base_digest", "base_digest"), ("ssh_digest", "ssh_digest"), ("built_at", "built_at")):
        setv("build", ck, str(d.get(jk, "") or ""))
except Exception:
    pass

# tailscale 运行态
def ts(*a):
    try:
        return subprocess.run(a, capture_output=True, text=True, timeout=8).stdout.strip()
    except Exception:
        return ""

ip = ts("tailscale", "ip", "-4")
setv("tailscale", "ts_ipv4", ip)
st = ts("sh", "-c", "tailscale status --json 2>/dev/null")
try:
    j = json.loads(st or "{}")
    self_d = j.get("Self", {}) or {}
    setv("tailscale", "hostname", self_d.get("HostName", "") or "")
    setv("tailscale", "magicdns_suffix", j.get("MagicDNSSuffix", "") or "")
except Exception:
    pass

# urls 三入口（对齐 magpie-gw 1546 口径）
mport = re.search(r'^config:\n(?:[ \t]+.*\n)*?[ \t]+web:[ \t]*"?([0-9]+)', s, re.M)
port = mport.group(1) if mport else "8000"
lan = get("config", "lan_ip")
setv("urls", "lan", "https://%s:%s" % (lan or "127.0.0.1", port) if lan else "")
setv("urls", "ts_ipv4", "https://%s" % ip if ip else "")
hn, mx = get("tailscale", "hostname"), get("tailscale", "magicdns_suffix")
setv("urls", "ts_name", "https://%s.%s" % (hn, mx) if hn and mx else "")

tmp = p + ".tmp"
open(tmp, "w").write(s)
os.replace(tmp, p)
print("[config-sync] generated 回写完成（变更 %d 处）" % changed)
PYEOF
}
