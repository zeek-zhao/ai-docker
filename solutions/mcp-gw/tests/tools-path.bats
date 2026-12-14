#!/usr/bin/env bats
# tools-path.bats —— 分区后镜像/宿主引用路径一致性（CI 127 回归防线，2026-12-15）
ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

@test "TP1 入口引用的 tools 路径全部实存（防分区断裂 127）" {
  refs=$(grep -oE '\$HERE/tools/[A-Za-z0-9_./-]+' "$ROOT/entrypoint.sh" | sort -u)
  [ -n "$refs" ]
  while IFS= read -r r; do
    p="$ROOT/${r#\$HERE/}"
    [ -e "$p" ] || { echo "断裂引用: $r"; return 1; }
  done <<< "$refs"
}

@test "TP2 Dockerfile verify 符号链接目标实存" {
  grep -q 'tools/runtime/verify.sh /usr/local/bin/verify' "$ROOT/dockerfiles/Dockerfile.final"
  [ -f "$ROOT/tools/runtime/verify.sh" ]
}

@test "TP3 deploy-up 引用路径全部实存" {
  refs=$(grep -oE '\$\{HERE\}/tools/[A-Za-z0-9_./-]+|tools/ops/[A-Za-z0-9_./-]+' "$ROOT/deploy-up.sh" | sort -u)
  [ -n "$refs" ]
  while IFS= read -r r; do
    case "$r" in
      \$\{HERE\}/*) p="$ROOT/${r#\$\{HERE\}/}" ;;
      *) p="$ROOT/$r" ;;
    esac
    [ -e "$p" ] || { echo "断裂引用: $r"; return 1; }
  done <<< "$refs"
}
