#!/bin/sh
# TD-021 T4 + v10 A6：从 tailscale status --json（stdin）提取主机信息
#   默认模式：输出 Self 的 IPv4 列表与 MagicDNS FQDN（去尾点）——entrypoint T2 探测与 Bats 用例复用
#   --peers 模式：额外输出在线 peer 的 100.x 地址 + hostname（S5：ping/可达性测试数据源）
# 解析失败输出空（不阻塞调用方）
if [ "${1:-}" = "--peers" ]; then
  jq -r '
    (.Self.TailscaleIPs[]? | select(type=="string" and contains("."))),
    (.Self.DNSName? | if type=="string" then sub("\\.$";"") else empty end),
    ( .Peer[]?
      | select(.Online == true)
      | (.TailscaleIPs[]? | select(type=="string" and contains("."))),
        (.DNSName? | if type=="string" then sub("\\.$";"") else empty end) )
  ' 2>/dev/null
else
  jq -r '(.Self.TailscaleIPs[]? | select(type=="string" and contains("."))), (.Self.DNSName? | if type=="string" then sub("\\.$";"") else empty end)' 2>/dev/null
fi
