#!/usr/bin/env bash
# 20-render.sh —— 配置渲染（render-config check/apply，来自 entrypoint-vpn.sh）
# v20-AC：VALUES 唯一来源 = 单一配置源（/run/devbox/deploy-state/devbox-ssh-config.yaml）
#   → 本模块从其 config.render + credentials + generated 段合成临时 values.yaml
#     （/run/devbox/render-values.yaml，喂给 render-config，接口不变）。
#   → config/values.default.yaml / profiles/*.env 已退役（v20-AC 批示，不兼容）。
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

render_values_from_config() {
  local CFG="/run/devbox/deploy-state/devbox-ssh-config.yaml"
  local OUT="/run/devbox/render-values.yaml"
  [ -f "$CFG" ] || { log "错误：唯一配置源缺失（$CFG）"; return 1; }
  python3 - "$CFG" "$OUT" <<'PYEOF'
import sys, re

src, out = sys.argv[1], sys.argv[2]
s = open(src).read()

def get(sec, key, d=""):
    cur = None
    for raw in s.splitlines():
        ln = re.sub(r'[ \t]+#.*$', '', raw)   # v20-AC：剥离行内注释（example 段头带注释曾致段头永不匹配）
        mh = re.match(r'^([ \t]*)([A-Za-z_][\w-]*):[ \t]*$', ln)
        if mh:
            cur = mh.group(2); continue
        if cur == sec:
            mv = re.match(r'^[ \t]+' + re.escape(key) + r':[ \t]*"?([^"\n]*)"?', ln)
            if mv:
                return (mv.group(1) or "").strip()
    return d

def esc(v):
    return v.replace('\\', '\\\\').replace('"', '\\"')

vpn_uuid = "<VLESS_UUID>"   # 05-vpn：凭证库按场景生成/持久化（保持既有链路）
lines = [
    "version: 1",
    "devbox:",
    '  user: "dev"',
    '  password: "%s"' % esc(get("credentials", "dev_password")),
    '  rootPassword: "%s"' % esc(get("credentials", "root_password")),
    "  git:",
    '    name: "%s"' % esc(get("render", "git_name")), 
    '    email: "%s"' % (get("render", "git_email") or ""),
    '    defaultBranch: "%s"' % (get("render", "git_default_branch") or "main"),
    "  ssh:",
    "    rsa: { private: \"\", public: \"\" }",
    "    ed25519: { private: \"\", public: \"\" }",
    "    ecdsa: { private: \"\", public: \"\" }",
    "  tokens:",
    '    _GH_TOKEN_prefix: "ghp_"',
    '    GH_TOKEN: "%s"' % esc(get("credentials", "gh_token")),
    "  tailscale:",
    '    apiKey: "%s"' % esc(get("credentials", "ts_api_key")),
    '    authKey: "%s"' % esc(get("credentials", "ts_authkey")),
    '    hostname: "%s"' % esc(get("generated", "tailscale", "hostname") or get("generated", "hostname") or ""),
    "vpn:",
    '  uuid: "%s"' % esc(get("config", "vpn_uuid") or vpn_uuid),
    '  path: "%s"' % esc(get("config", "vpn_path") or get("render", "vpn_path") or "/vless"),
    'publicHost: "%s"' % esc(get("render", "public_host") or ""),
]
open(out, "w").write("\n".join(lines) + "\n")
print("[render-bridge] values 合成完成：%s" % out)
PYEOF
}

render_config() {
# ---------------------------------------------------------------------------
# 1) 配置渲染（v20-AC：VALUES 由唯一配置源合成）
# ---------------------------------------------------------------------------
render_values_from_config || return 1
VALUES="/run/devbox/render-values.yaml"

RENDER_OK=0
if [ -x "$RENDER" ] && [ -f "$IMG_CFG/manifest.yaml" ] && [ -n "$VALUES" ]; then
  log "渲染配置：manifest=$IMG_CFG/manifest.yaml values=$VALUES"
  if "$RENDER" --manifest "$IMG_CFG/manifest.yaml" --values "$VALUES" \
        --config-root "$IMG_CFG" --mode check; then
    if "$RENDER" --manifest "$IMG_CFG/manifest.yaml" --values "$VALUES" \
          --config-root "$IMG_CFG" --mode apply; then
      RENDER_OK=1
      log "配置渲染完成"
    else
      log "错误：配置渲染失败（apply）"
    fi
  else
    log "错误：配置校验未通过（check）"
  fi
  if [ "$RENDER_OK" != "1" ] && [ "$STRICT" = "1" ]; then
    log "WB_STRICT_RENDER=1，渲染失败即退出"
    exit 1
  fi
else
  log "警告：渲染器或清单缺失（$RENDER / $IMG_CFG/manifest.yaml），跳过渲染"
fi
}
