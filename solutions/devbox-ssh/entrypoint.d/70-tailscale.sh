#!/usr/bin/env bash
# =============================================================================
# 70-tailscale.sh —— 桩（devbox-ssh 基线不含 Tailscale 探测）
#   devbox-dsh 层以同名文件覆盖本桩：真身提供 detect_tailscale()
#   （共享 netns tailscale0 探测 + MagicDNS 反查 + ts-hosts 落盘）。
#   Tailscale 节点本体由 devbox-ts sidecar 承担（serve 443 由 TS_SERVE_CONFIG 配置）。
# =============================================================================
detect_tailscale() { log "Tailscale 由 devbox-ts sidecar 承担（基线不做 netns 探测）"; }
