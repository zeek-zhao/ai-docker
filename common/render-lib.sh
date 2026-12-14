#!/usr/bin/env bash
# =============================================================================
# render-lib.sh —— 渲染时间戳公共件（W0-6 / KEY-04 最小实现，2026-12-15）
#
# 目的（实施计划 v1.3 KEY-04「生成配置元信息规范」）：
#   所有渲染生成的配置头部带来源与时间戳三要素——
#     # generated: <方案名>@<主机名> <YYYY-MM-DD HH:MM>   首次生成时间+来源，不随更新变化
#     # updated:   <YYYY-MM-DD HH:MM>                      每次重渲染刷新
#   使配置可溯源由哪台主机、何时生成/更新。
#
# 函数：
#   render_header <方案名> [输出文件]
#     无输出文件                       → 头部两行打印到 stdout（供模板/管道拼接）。
#     输出文件不存在                   → 创建文件并写入头部两行。
#     输出文件已有 # generated: 行     → 更新场景：保留原 generated 行，
#                                        刷新 updated 行；无 updated 行则在
#                                        generated 行后补一行。
#     输出文件存在但无 generated 行    → 前置追加场景：头部两行插到文件首。
#   render_mark_updated <文件>
#     仅刷新 # updated: 行（sed 封装），generated 行与其余内容不动；
#     文件不存在或无 # updated: 行 return 1（不盲插，头部应先经 render_header 生成）。
#
# 主机名来源：HOSTNAME env 优先（可覆写，供测试与多机场景溯源）；
#   未设时回退 hostname -s，仍不可得则 'unknown-host'。
# 时间戳格式：date +'%F %R'（YYYY-MM-DD HH:MM，本地时区）。
#
# 约束：
#   · 头部一律为注释行（# 前缀），对 sh/conf/yaml 形态渲染产物无解析副作用。
#   · 本库只管头部元信息，不实现渲染引擎本体（模板接线归各方案，Wave-1）；
#     与 credentials.sh（common/config/）同属 common 公共件，不引入第二套凭证/渲染逻辑。
# 依赖：bash、coreutils（date/mktemp）、sed、awk、grep；无其他外部依赖。
# =============================================================================

# render_header <方案名> [输出文件]
#   输出/维护头部两行（generated+updated）；各场景语义见文件头注释。
#   方案名缺失 return 1；文件写入失败 return 1（stderr 提示，不静默）。
render_header() {
  local plan="$1" out="$2" host ts tmp
  [ -n "$plan" ] || {
    printf '[render] 用法: render_header <方案名> [输出文件]\n' >&2
    return 1
  }
  host="${HOSTNAME:-$(hostname -s 2>/dev/null || printf 'unknown-host')}"
  ts="$(date +'%F %R')"
  if [ -z "$out" ]; then
    # 无输出文件：stdout 输出头部两行
    printf '# generated: %s@%s %s\n# updated: %s\n' "$plan" "$host" "$ts" "$ts"
    return 0
  fi
  if [ ! -f "$out" ]; then
    # 文件不存在：创建并写入头部
    printf '# generated: %s@%s %s\n# updated: %s\n' "$plan" "$host" "$ts" "$ts" > "$out" || {
      printf '[render] 写入失败: %s\n' "$out" >&2
      return 1
    }
    return 0
  fi
  if grep -q '^# generated: ' "$out"; then
    # 更新场景：保留 generated 行；updated 行有则刷新、无则在 generated 行后补
    tmp="$(mktemp)" || return 1
    awk -v upd="# updated: $(date +'%F %R')" '
      /^# updated: /  { print upd; seen=1; next }
                      { print }
      /^# generated: / && seen != 1 { print upd; seen=1 }
    ' "$out" > "$tmp" && mv "$tmp" "$out" || {
      rm -f "$tmp"
      printf '[render] 刷新 updated 失败: %s\n' "$out" >&2
      return 1
    }
    return 0
  fi
  # 前置追加场景：文件存在但无 generated 头部，头部两行插到文件首
  tmp="$(mktemp)" || return 1
  { printf '# generated: %s@%s %s\n# updated: %s\n' "$plan" "$host" "$ts" "$ts"; cat "$out"; } > "$tmp" \
    && mv "$tmp" "$out" || {
    rm -f "$tmp"
    printf '[render] 前置追加失败: %s\n' "$out" >&2
    return 1
  }
  return 0
}

# render_mark_updated <文件>
#   仅把 # updated: 行刷新为当前时间（sed 封装）；generated 行与其余内容不动。
#   文件缺失/无 updated 行 return 1。
render_mark_updated() {
  local f="$1" tmp
  if [ -z "$f" ] || [ ! -f "$f" ]; then
    printf '[render] 用法: render_mark_updated <文件>（文件须已存在）\n' >&2
    return 1
  fi
  grep -q '^# updated: ' "$f" || {
    printf '[render] %s 无 # updated: 行，拒绝盲插（应先经 render_header 生成头部）\n' "$f" >&2
    return 1
  }
  tmp="$(mktemp)" || return 1
  sed "s|^# updated: .*|# updated: $(date +'%F %R')|" "$f" > "$tmp" \
    && mv "$tmp" "$f" || {
    rm -f "$tmp"
    printf '[render] 刷新 updated 失败: %s\n' "$f" >&2
    return 1
  }
  return 0
}
