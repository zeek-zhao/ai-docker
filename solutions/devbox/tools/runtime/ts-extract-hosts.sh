#!/bin/sh
# TD-021 T4：从 tailscale status --json（stdin）提取 Self 的 IPv4 列表与 MagicDNS FQDN（去尾点）
# 供 entrypoint.sh T2 探测与 Bats 用例复用；解析失败输出空（不阻塞调用方）
jq -r '(.Self.TailscaleIPs[]? | select(type=="string" and contains("."))), (.Self.DNSName? | if type=="string" then sub("\\.$";"") else empty end)' 2>/dev/null
