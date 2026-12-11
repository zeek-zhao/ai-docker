#!/usr/bin/env bash
# =============================================================================
# 50-magpie.sh —— 桩（devbox-ssh 基线不含 Magpie 容器探测）
#   devbox-dsh 层以同名文件覆盖本桩：真身提供 ensure_magpie_keys()/start_magpie()
#   （网关 key 保障 + http://magpie:3430 就绪探测 + /run/devbox/magpie/enabled 门控）。
# =============================================================================
ensure_magpie_keys() { :; }
start_magpie() { log "Magpie 未随 devbox-ssh 基线部署（独立容器；ENABLE_MAGPIE=0）"; }
