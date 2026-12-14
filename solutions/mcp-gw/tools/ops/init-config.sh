#!/usr/bin/env bash
# init-config 薄壳：交互式生成 / --from-legacy 迁移 / --from-backup（备份仓旧快照→v3）
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "${HERE}/init-config.py" "$@"
