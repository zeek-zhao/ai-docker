#!/bin/sh
# =============================================================================
# docker-entrypoint.sh —— magpie 自研镜像入口（RF v14 / v16）
# 职责：
#   1) v16（RF-005 M1）：烘焙插件种子用官方 `magpie plugin add` 逐个幂等安装到
#      $MAGPIE_HOME/plugins——0.1.59xx 只认 plugins.yml 注册表（v14 直接拷 node_modules/
#      改旧路径都不注册，`magpie plugins` 恒空，RF-005 §0 实锤）；已注册的跳过。
#      种子清单来自镜像内 /opt/magpie-seed/plugins/package.json（gen-magpie-plugin-list.sh 生成）。
#   2) v15（RF-004 T2）：可选 MAGPIE_PROVIDERS="供应商=key,…" 上游供应商种子（幂等，失败只告警）
#   3) 注入 key 环境变量后以 serve 模式启动（不用 --gateway 模式——M15 教训）
# =============================================================================
set -eu

MAGPIE_HOME="${MAGPIE_HOME:-/data}"
export HOME="$MAGPIE_HOME"
SEED_PKG="/opt/magpie-seed/plugins/package.json"

MAGPIE_BIN="$(command -v magpie || echo /magpie)"
[ -x "$MAGPIE_BIN" ] || { echo "[magpie][FATAL] 找不到 magpie 可执行" >&2; exit 1; }

mkdir -p "$MAGPIE_HOME/plugins"

# 种子插件：逐个 plugin add（magpie 自装自注册，走容器代理与 npm 镜像）；已在列表的跳过
if [ -f "$SEED_PKG" ]; then
  CURRENT="$("$MAGPIE_BIN" plugin list --json 2>/dev/null || echo '[]')"
  NODE_BIN="$(command -v node || true)"
  if [ -n "$NODE_BIN" ]; then
    "$NODE_BIN" -e '
      const fs = require("fs");
      const seed = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
      let cur = []; try { cur = JSON.parse(process.argv[2]); } catch {}
      const have = new Set();
      for (const p of Array.isArray(cur) ? cur : (cur.plugins || [])) {
        const s = String(p.spec || "");
        have.add(s.replace(/^github:/, ""));
        const base = s.split("/").pop(); if (base) have.add(base);
        for (const pv of p.provides || []) have.add(String(pv));
      }
      for (const pv of (cur.providers || [])) have.add(String(pv.id || ""));
      for (const [name, spec] of Object.entries(seed.dependencies || {}))
        console.log(have.has(name) ? "SKIP\t" + name : "ADD\t" + (String(spec).startsWith("github:") ? spec : name));
    ' "$SEED_PKG" "$CURRENT" | while IFS="	" read -r op name; do
      if [ "$op" = "ADD" ]; then
        echo "[magpie] plugin add $name ..."
        "$MAGPIE_BIN" plugin add "$name" >/dev/null 2>&1 \
          && echo "[magpie] plugin add $name: ok" \
          || echo "[magpie][WARN] plugin add $name: 失败（网络/镜像不可达时下次启动重试）" >&2
      fi
    done
  fi
fi

# v15 T2：上游模型供应商种子（幂等；key 为空/重复注入失败只告警不阻断启动）
if [ -n "${MAGPIE_PROVIDERS:-}" ]; then
  echo "$MAGPIE_PROVIDERS" | tr ',' '\n' | while IFS='=' read -r pname pkey; do
    [ -n "$pname" ] && [ -n "$pkey" ] || continue
    if "$MAGPIE_BIN" provider add "$pname" "$pkey" >/dev/null 2>&1; then
      echo "[magpie] provider add $pname: ok"
    else
      echo "[magpie] provider add $pname: 跳过（已存在或失败）"
    fi
  done
fi

cd "$HOME"
# serve 模式（gateway + web 同进程）：仅此模式会把 MAGPIE_GATEWAY_KEY 种入 caller-keys.json
# （web 模式不种，DSH 供给链 401——2026-12-07 实测）；--web 兼面板，gateway 监听 MAGPIE_ADDR(3425)
exec "$MAGPIE_BIN" serve --web="${MAGPIE_WEB_ADDR:-0.0.0.0:3430}"
