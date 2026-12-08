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
  # v18 P1：plugin list --json 可能超 MAX_ARG_STRLEN（单参数 ≤128KB），argv 直传触发
  # "Argument list too long"（E2BIG；set -e 下进程直接退出）——改走临时文件传递
  CURRENT_TMP="$(mktemp /tmp/magpie-current.XXXXXX)"
  "$MAGPIE_BIN" plugin list --json >"$CURRENT_TMP" 2>/dev/null || printf '[]' >"$CURRENT_TMP"
  CURRENT="$(cat "$CURRENT_TMP")"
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
    ' "$SEED_PKG" "$CURRENT_TMP" | while IFS="	" read -r op name; do
      if [ "$op" = "ADD" ]; then
        echo "[magpie] plugin add $name ..."
        "$MAGPIE_BIN" plugin add "$name" >/dev/null 2>&1 \
          && echo "[magpie] plugin add $name: ok" \
          || echo "[magpie][WARN] plugin add $name: 失败（网络/镜像不可达时下次启动重试）" >&2
      fi
    done
    rm -f "$CURRENT_TMP"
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

# v17 P0：DSH 检测 shim——magpie Agents 页靠 `dsh --version` 判定安装态（internal/agent/dsh.go
# InstalledVersion），容器内无 dsh CLI 时恒显 not detected。放一个只答版本的 shim（/data 卷持久化）。
if [ ! -x "$MAGPIE_HOME/bin/dsh" ]; then
  mkdir -p "$MAGPIE_HOME/bin"
  printf '#!/bin/sh\ncase "$1" in --version|-v) echo 0.2.1 ;; *) exit 0 ;; esac\n' > "$MAGPIE_HOME/bin/dsh"
  chmod +x "$MAGPIE_HOME/bin/dsh"
fi
export PATH="$MAGPIE_HOME/bin:$PATH"
# login shell（sh -lc）会重置 PATH，登录式探测 `command -v dsh` 须在标准 PATH 内：
ln -sf "$MAGPIE_HOME/bin/dsh" /usr/local/bin/dsh 2>/dev/null || true

# v17 P0：DSH home 共享卷（compose ./data/.dsh:/data/.dsh）——magpie 扫 HOME/.dsh 才把
# DeepSeek Harness 纳入 Agents 页（默认可见、可管模型/MCP/技能）；缺失时只告警不阻断。
[ -d "$MAGPIE_HOME/.dsh/profiles" ] || echo "[magpie][WARN] $MAGPIE_HOME/.dsh 不存在：DSH home 共享卷未挂载，Agents 页将看不到 DeepSeek Harness" >&2

cd "$HOME"

# RF-007 桥接：magpie 的 library sync 对 dsh 只下发供应商+模型（profiles/*/cordis.patch.yml），
#   指令与技能不下发（DSH 无原生 instructions 配置项）。桥接为 glue 循环（30s 幂等）：
#   ① library/instructions.md → DSH 工作区 PROJECT.md 托管块（MemSearch 读工作区规则文件）
#   ② library/skills/* → 共享 data/.dsh/skills/（DSH 技能目录 ~/.dsh/skills 即此 bind）
#   权限基准与 60-dsh.sh 守卫一致：1000:1000（dev），目录 775、文件 664。
_DSH_UID=1000
_lib_glue() {
  _chg=0
  # ① PROJECT.md 托管块（MARKER 成对替换，缺失则追加）
  if [ -s /data/library/instructions.md ]; then
    # DSH 原生指令通道：工作区根 AGENTS.md 会被自动注入会话系统上下文
    _ws=/mnt/devdata/AGENTS.md
    mkdir -p /mnt/devdata
    [ -f "$_ws" ] || { printf '# devbox 工作区\n' > "$_ws"; }
    _blk_start="<!-- BEGIN magpie-library-instructions (managed) -->"
    _blk_end="<!-- END magpie-library-instructions -->"
    if grep -qF "$_blk_start" "$_ws"; then
      sed -i "/^${_blk_start}$/,/^${_blk_end}$/d" "$_ws"
    fi
    { printf '%s\n' "$_blk_start"; cat /data/library/instructions.md; printf '%s\n' "$_blk_end"; } >> "$_ws"
    chown "$_DSH_UID:$_DSH_UID" "$_ws" 2>/dev/null; chmod 664 "$_ws" 2>/dev/null || true
    # MemSearch 维护通道：PROJECT.md（记忆摘要的规则上下文）
    _ws2=/mnt/devdata/PROJECT.md
    _bs2="# BEGIN magpie-library-instructions (managed)"
    _be2="# END magpie-library-instructions"
    [ -f "$_ws2" ] || { printf '# devbox 工作区\n' > "$_ws2"; }
    if grep -qF "$_bs2" "$_ws2"; then
      sed -i "/^${_bs2}$/,/^${_be2}$/d" "$_ws2"
    fi
    { printf '%s\n' "$_bs2"; cat /data/library/instructions.md; printf '%s\n' "$_be2"; } >> "$_ws2"
    chown "$_DSH_UID:$_DSH_UID" "$_ws2" 2>/dev/null; chmod 664 "$_ws2" 2>/dev/null || true
    _chg=1
  fi
  # ② 技能目录镜像（内容级 diff，避免整目录反复 cp 抖动）
  if [ -d /data/library/skills ]; then
    for _sk in /data/library/skills/*/; do
      _name="$(basename "$_sk")"; _dst="/data/.dsh/skills/$_name"
      mkdir -p "$_dst"
      if ! diff -r -q "$_sk" "$_dst" > /dev/null 2>&1; then
        cp -a "$_sk." "$_dst/" 2>/dev/null && _chg=1
      fi
    done
    # v18 P1：set -e 下 `[ -d … ] && …` 链在目录缺失时整链返回 1 → 静默退出；显式 || true 兜底
    if [ -d /data/.dsh/skills ]; then
      chown -R "$_DSH_UID:$_DSH_UID" /data/.dsh/skills 2>/dev/null || true
      find /data/.dsh/skills -type d -exec chmod 775 {} + 2>/dev/null || true
      find /data/.dsh/skills -type f -exec chmod 664 {} + 2>/dev/null || true
    fi
  fi
  if [ "$_chg" = "1" ]; then echo "[magpie][glue] library 指令/技能已桥接到 DSH 工作区与技能目录"; fi
}
_lib_glue
( while :; do sleep 30; _lib_glue; done ) &

# serve 模式（gateway + web 同进程）：仅此模式会把 MAGPIE_GATEWAY_KEY 种入 caller-keys.json
# （web 模式不种，DSH 供给链 401——2026-12-07 实测）；--web 兼面板，gateway 监听 MAGPIE_ADDR(3425)
exec "$MAGPIE_BIN" serve --web="${MAGPIE_WEB_ADDR:-0.0.0.0:3430}"
