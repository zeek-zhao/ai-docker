#!/usr/bin/env bats
# =============================================================================
# ts-lan.bats —— Tailscale 局域网可达性测试（v8 沿用 v7，TL1~TL5）
# 运行：tests/run-tests.sh（容器内 bats /tests/ts-lan.bats）
# 归属注记（GAP-02 · 2026-12-15 TS-04 同批 git mv）：本件自 solutions/devbox-dsh/tests/
# 迁入 devbox-gw/tests/（用例内容未变）；devbox-dsh 容器内默认矩阵不再含本件。
# 说明：TL1~TL3/TL5 为容器内可验的解析/格式/收集断言；TL4 真机 100.x 可达需第二台 TS 设备，
#       无环境时 SKIP 并写明原因（与 v8 §"未实测项"口径一致，不声称通过）。
# =============================================================================
setup() {
  RUN=/run/devbox
  TS_FILE="$RUN/dsh/ts-hosts"
  TS_CACHE=/var/lib/devbox/ts-hosts.cache
  TRUST="$RUN/dsh/trusted-hosts.txt"
}
_is_100x() { [[ "$1" =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; }

@test "TL1 Given ts-extract-hosts When 解析样例 status Then 输出 100.x IPv4 + MagicDNS 去尾点" {
  command -v ts-extract-hosts.sh >/dev/null || skip "无 ts-extract-hosts.sh"
  out=$(echo '{"Self":{"TailscaleIPs":["100.64.1.2","fd7a::1"],"DNSName":"devbox.tail.ts.net."}}' | ts-extract-hosts.sh)
  [ "$(printf '%s\n' "$out" | grep -cx '100.64.1.2')" = "1" ]
  printf '%s\n' "$out" | grep -qx 'devbox.tail.ts.net'
  ! printf '%s\n' "$out" | grep -q 'fd7a'
  ! printf '%s\n' "$out" | grep -q '\.$'
}

@test "TL2 Given Tailscale 探测产物 When 查 ts-hosts/cache Then 至少一个文件含 100.x" {
  local any=""
  for f in "$TS_FILE" "$TS_CACHE"; do
    [ -s "$f" ] || continue
    grep -qE '^100\.[0-9]+\.[0-9]+\.[0-9]+' "$f" && any="$f" && break
  done
  [ -n "$any" ] || skip "TS 未接入/无凭证环境（ts-hosts 与 cache 均无 100.x），TL2 SKIP"
  echo "100.x 来源: $any"
}

@test "TL3 Given ts-hosts 内 IPv4 When 校验格式 Then 全部为合法 100.x/64 段地址" {
  local src=""
  for f in "$TS_FILE" "$TS_CACHE"; do [ -s "$f" ] && src="$f" && break; done
  [ -n "$src" ] || skip "无 ts-hosts/cache，TL3 SKIP"
  local line bad=0
  while IFS= read -r line; do
    case "$line" in
      100.*) _is_100x "$line" || bad=$((bad+1)) ;;
      ''|\#*) : ;;
      *) : ;;  # MagicDNS 域名跳过
    esac
  done < "$src"
  [ "$bad" -eq 0 ]
}

@test "TL4 Given 第二台 TS 设备 When 经 100.x 访问 /healthz Then 200（有环境才测）" {
  [ -n "${TS_PEER_100X:-}" ] || skip "未设置 TS_PEER_100X（对端 100.x 地址），TL4 SKIP：无第二台 TS 设备不测真机可达"
  _is_100x "$TS_PEER_100X" || skip "TS_PEER_100X 非 100.x 格式，TL4 SKIP"
  local code; code=$(curl -sk --max-time 8 -o /dev/null -w '%{http_code}' "${DEVBOX_BURL:-https://${TS_PEER_100X}:8080}/healthz" 2>/dev/null || true)
  [ "$code" = "200" ]
}

@test "TL5 Given DSH 信任收集 When 查 trusted-hosts Then 含 TS 100.x（有则必被纳入）" {
  local src=""
  for f in "$TS_FILE" "$TS_CACHE"; do [ -s "$f" ] && src="$f" && break; done
  [ -n "$src" ] || skip "无 ts-hosts/cache，TL5 SKIP"
  grep -qE '^100\.[0-9]+\.[0-9]+\.[0-9]+' "$src" || skip "ts-hosts 无 100.x，TL5 SKIP"
  [ -s "$TRUST" ] || skip "DSH 未生成 trusted-hosts.txt，TL5 SKIP"
  grep -qE '^100\.[0-9]+\.[0-9]+\.[0-9]+' "$TRUST"
}

@test "TL6 Given 局域网其他机器 When ping 连通性 Then 通（有环境才测）" {
  [ "${RUN_SKIP_CASES:-0}" = "1" ] && skip "RUN_SKIP_CASES=1：真机用例统一 SKIP"
  [ -n "${LAN_PING_HOST:-}" ] || skip "未设置 LAN_PING_HOST（局域网对端 IPv4），TL6 SKIP：无第二台内网机器不测"
  ping -c 2 -W 3 "$LAN_PING_HOST" >/dev/null 2>&1
}

@test "TL7 Given TS peer When ping 连通性 Then 通（有环境才测）" {
  [ "${RUN_SKIP_CASES:-0}" = "1" ] && skip "RUN_SKIP_CASES=1：真机用例统一 SKIP"
  [ -n "${TS_PEER_100X:-}" ] || skip "未设置 TS_PEER_100X，TL7 SKIP：无第二台 TS 设备不测"
  _is_100x "$TS_PEER_100X" || skip "TS_PEER_100X 非 100.x 格式，TL7 SKIP"
  ping -c 2 -W 3 "$TS_PEER_100X" >/dev/null 2>&1
}
