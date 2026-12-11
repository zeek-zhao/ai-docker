#!/usr/bin/env bash
# =============================================================================
# 60-dsh.sh —— 桩（devbox-ssh 基线不含 DSH）
#   devbox-dsh 层以同名文件覆盖本桩（layered copy_entries 覆盖机制）：
#   真身提供 start_dsh()（DSH web 拉起/token/档案/权限守卫）。
# =============================================================================
start_dsh() { log "DSH 未随 devbox-ssh 基线部署（devbox-dsh 层提供；ENABLE_DSH=0）"; }
