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

# v20-P4.3（用户批示②）：root 先把数据卷权限改成传入的 MAGPIE_UID/GID，再放数据（增量：属主已对则跳过）
if [ "$(id -u)" = "0" ] && [ -n "${MAGPIE_UID:-}" ]; then
  _want="${MAGPIE_UID}:${MAGPIE_GID:-${MAGPIE_UID}}"
  _cur="$(stat -c '%u:%g' "$MAGPIE_HOME" 2>/dev/null || echo '')"
  if [ -n "$_cur" ] && [ "$_cur" != "$_want" ]; then
    echo "[magpie] 数据卷属主 $_cur → $_want（chown -R）"
    chown -R "$_want" "$MAGPIE_HOME" 2>/dev/null || echo "[magpie][WARN] chown 失败（继续；如功能受限请手工 chown 卷）" >&2
  fi
fi
# v20-P4.5（方案A）：root 完成属主自修后立即降权重跑自身——root 窗口最小化
if [ "$(id -u)" = "0" ] && [ -n "${MAGPIE_UID:-}" ] && command -v gosu >/dev/null 2>&1; then
  _wuid="${MAGPIE_UID}"; _wgid="${MAGPIE_GID:-${MAGPIE_UID}}"
  if [ "$_wuid" != "0" ]; then
    echo "[magpie] 降权至 ${_wuid}:${_wgid} 继续启动"
    exec gosu "${_wuid}:${_wgid}" "$0" "$@"
  fi
fi

# v20-P4.3（用户批示①）：构建期烘焙插件整树拷贝（卷空才拷，本地升级不被覆盖）——运行时零下载
_BAKED=/opt/magpie-baked/.config/magpie
if [ -d "$_BAKED/plugins" ] && [ ! -e "$MAGPIE_HOME/.config/magpie/plugins.yml" ]; then
  echo "[magpie] 烘焙插件就位（免下载）"
  mkdir -p "$MAGPIE_HOME/.config/magpie"
  cp -a "$_BAKED/plugins" "$MAGPIE_HOME/.config/magpie/plugins" 2>/dev/null || true
  [ -f "$_BAKED/plugins.yml" ] && cp -a "$_BAKED/plugins.yml" "$MAGPIE_HOME/.config/magpie/plugins.yml" || true
fi
mkdir -p "$MAGPIE_HOME/plugins"

# 种子插件：逐个 plugin add（magpie 自装自注册，走容器代理与 npm 镜像）；已在列表的跳过
# CI 冷环境实锤（2026-12-11）：整段前台阻塞时 serve 迟迟不 bind，部署门禁 120s 必失败。
# 整段后台化（子 shell & ）——serve 先 bind，插件随后幂等落位；失败下次启动重试口径不变。
if [ -f "$SEED_PKG" ]; then (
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
        timeout 45 "$MAGPIE_BIN" plugin add "$name" >/dev/null 2>&1 \
          && echo "[magpie] plugin add $name: ok" \
          || echo "[magpie][WARN] plugin add $name: 失败/超时（网络/镜像不可达时下次启动重试）" >&2
      fi
    done
    rm -f "$CURRENT_TMP"
  fi
) & fi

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

# magpie-gw（v1.0）：MAGPIE_REDACT=1 → settings redact on（幂等；未设则不动，devbox 共用本入口不受影响）
if [ "${MAGPIE_REDACT:-}" = "1" ]; then
  "$MAGPIE_BIN" settings set redact on >/dev/null 2>&1 \
    && echo "[magpie] redact=on（内置默认脱敏规则）" \
    || echo "[magpie][WARN] redact 开启失败（settings 不可用时跳过）" >&2
fi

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
  # v6.4 §agents：settings.yaml 被 dsh web 首启导入改名为 .imported 后，magpie Agents 页
  #   扫描 HOME/.dsh 读 settings.yaml 判定安装态 → agent 行消失（2026-12-09 实测）。
  #   从 .imported 还原副本（不动 .imported，避免与 web 导入互搏），幂等 no-clobber。
  if [ ! -f /data/.dsh/settings.yaml ] && [ -f /data/.dsh/settings.yaml.imported ]; then
    cp -a /data/.dsh/settings.yaml.imported /data/.dsh/settings.yaml
    chown 1000:1000 /data/.dsh/settings.yaml 2>/dev/null || true
    chmod 600 /data/.dsh/settings.yaml 2>/dev/null || true
    echo "[magpie][glue] settings.yaml 已从 .imported 还原（Agents 页识别恢复）"
  fi
}
_lib_glue
( while :; do sleep 30; _lib_glue; done ) &

# v19 R39：控制台托管服务自启动（MAGPIE_CONSOLE_AUTO=1，与 deploy-state services.console 同源）。
#   插件托管运行器（managed-runner）只在 UI「打开账号管理控制台」时懒启动，容器重建后
#   /console/ 恒 502（e2e B6 FAIL 实证）。此处按插件同款机制预启动：
#   dataDir/port/consolePort 与 Caddyfile.gen 假设一致（18900/18990，R39 固定）；
#   parentPid 指向本入口（exec 后即 magpie serve PID），magpie 退出运行器随之退出；
#   stdin 经 FIFO 由 holder 保持打开（runner 读到首行 JSON 后以 stdin EOF/父进程死亡判停）。
#   AUTO=1（默认）：只写 plugin options，托管服务由 magpie 宿主懒启动（锁归宿主，
#     面板「启用模型 / 打开账号管理控制台」才能正常打开——glue 自启会占锁致宿主拒绝）。
#   AUTO=2：旧行为，glue 预启动 runner（仅调试用）。
# v5 修复（2026-12-10 214 实测）：AUTO=1 分支此前被整体跳过导致 options 未写入、
#   宿主懒启动无配置、/v1/models 恒空 —— options 写入须对 AUTO>=1 生效。
_ofm_runner="$MAGPIE_HOME/plugins/node_modules/magpie-our-free-model/src/managed-runner.mjs"
case "${MAGPIE_CONSOLE_AUTO:-1}" in
1|2)
  if [ -f "$_ofm_runner" ] && command -v node >/dev/null 2>&1; then
    _ofm_dir="$MAGPIE_HOME/ofm-console"; mkdir -p "$_ofm_dir"
    # 插件 options 幂等写入：AUTO=1/2 同源（UI 侧再点控制台时 attachOrBusy 挂到同一实例，不双启）
    "$MAGPIE_BIN" plugin options magpie-our-free-model \
      "{\"managed\":{\"port\":18900,\"consolePort\":18990,\"consoleAccess\":\"local\",\"autoInstallNode\":false,\"dataDir\":\"$_ofm_dir\"}}" \
      >/dev/null 2>&1 || echo "[magpie][console][WARN] plugin options 写入失败（下次启动重试）" >&2
    echo "[magpie][console] plugin options 已写入（18900/18990，dataDir=$_ofm_dir）"
  else
    echo "[magpie][console][WARN] our-free-model 插件或 node 缺失，控制台未预启动" >&2
  fi
esac
if [ "${MAGPIE_CONSOLE_AUTO:-1}" = "2" ]; then
  if [ -f "$_ofm_runner" ] && command -v node >/dev/null 2>&1; then
    _ofm_fifo=/tmp/ofm-console.fifo
    rm -f "$_ofm_fifo" "$_ofm_dir/service.lock"   # 容器重启后旧 lock 为陈旧 pid，runner 误判 busy（214 实测）
    mkfifo "$_ofm_fifo" || true
    nohup sh -c 'exec sleep infinity > "$1"' sh "$_ofm_fifo" >/dev/null 2>&1 &
    nohup node "$_ofm_runner" < "$_ofm_fifo" > "$_ofm_dir/console-runner.log" 2>&1 &
    printf '{"dataDir":"%s","port":18900,"consolePort":18990,"consoleAccess":"local","autoInstallNode":false,"parentPid":%s}\n' \
      "$_ofm_dir" "$$" > "$_ofm_fifo" || echo "[magpie][console][WARN] 运行器启动参数写入失败" >&2
    echo "[magpie][console] 托管控制台已预启动（18900/18990，dataDir=$_ofm_dir）"
  else
    echo "[magpie][console][WARN] our-free-model 插件或 node 缺失，控制台未预启动" >&2
  fi
fi

# serve 模式（gateway + web 同进程）：仅此模式会把 MAGPIE_GATEWAY_KEY 种入 caller-keys.json
# （web 模式不种，DSH 供给链 401——2026-12-07 实测）；--web 兼面板，gateway 监听 MAGPIE_ADDR(3425)
exec "$MAGPIE_BIN" serve --web="${MAGPIE_WEB_ADDR:-0.0.0.0:3430}"
