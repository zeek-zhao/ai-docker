#!/usr/bin/env bash
# =============================================================================
# backup-lib.sh —— 备份公共函数库（v6.5 通用化，ISO：develop/devbox/docs/备份通用化.md）
# 供 backup-credentials.sh（本机全量）与 workbuddy/scripts/backup-values.sh（部署 values）
# 复用；只放与"具体环境无关"的逻辑。
# =============================================================================
# backup_indent4 —— YAML 块标量整体缩进 4 格（行尾保证 \n）
backup_indent4(){ awk '{printf "    %s\n", $0}'; }

# backup_collect_routes <caddyfile> —— 输出 "路径 上游端口" 行（tsipv/tsipv4 站点清单数据源）
# 解析规则：handle/handle_path 块内首条 reverse_proxy 127.0.0.1:<port>；@matcher 行跳过
backup_collect_routes(){
  local f="$1"
  [ -f "$f" ] || return 0
  awk '
    /^[ \t]*handle_path[ \t]+/ && $2 !~ /^@/ { cur=$2; next }
    /^[ \t]*handle[ \t]+/ && $2 !~ /^[@{]/ { cur=$2; next }
    /^[ \t]*reverse_proxy[ \t]+127\.0\.0\.1:/ {
      p=$2; sub(/^127\.0\.0\.1:/,"",p); gsub(/[^0-9]/,"",p)
      if (cur!="" && p!="") print cur, p
      cur=""
    }
  ' "$f" | sort -u
}

# backup_git_push <repo_dir> <token_file> <commit_msg> —— 统一提交推送（身份硬编码合规）
# 返回 0=已推送/无变化
backup_git_push(){
  local repo="$1" token_file="$2" msg="$3"
  [ -d "$repo/.git" ] || { echo "错误：备份仓不存在：$repo" >&2; return 1; }
  [ -f "$token_file" ] && \
    git -C "$repo" remote set-url origin "https://x-access-token:$(cat "$token_file")@github.com/zeek-zhao/backup.git"
  git -C "$repo" add -A
  git -C "$repo" -c user.name=zeek.zhao -c user.email=zeek.zhao@foxmail.com commit -m "$msg" >/dev/null 2>&1 \
    || { echo "[backup] 无变化，跳过推送"; return 0; }
  git -C "$repo" push 2>&1 | tail -1
}

# backup_push_file <repo_dir> <subdir> <name> <file> <token_file> <msg>
backup_push_file(){
  local repo="$1" sub="$2" name="$3" file="$4" token_file="$5" msg="$6"
  mkdir -p "$repo/$sub"
  cp "$file" "$repo/$sub/$name"
  backup_git_push "$repo" "$token_file" "$msg"
}
