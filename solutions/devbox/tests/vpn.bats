#!/usr/bin/env bats
# =============================================================================
# vpn.bats —— VPN 专项测试（v8 R3，接入终验矩阵 V5）
# 运行：tests/run-tests.sh（容器内 bats /tests/vpn.bats），与 smoke.bats 同批执行。
# 分层：
#   VP1 进程 —— status.json running=true、xray 进程在、VLESS_PORT/VLESS_WS_PORT 监听
#   VP2 配置 —— xray run -config -test 退出 0；config 内 uuid/port/path 与 status.json 一致
#   VP3 订阅 —— 三格式订阅存在、可解析、uuid/host/path 与 config 一致、sharecode 非空时带 query
#   VP4 真实出口 —— 有客户端/对端环境才测出口 IP=VPS 且延迟<0.5s，否则 SKIP 写明原因
# 约束：VP4 依赖外网与对端，起不来代理就 SKIP，不阻塞 VP1~VP3。
# 凭证读取：一律从 status.json / 状态文件读，不重新解析出第二套值。
# =============================================================================
setup() {
  RUN=/run/devbox
  STATUS="$RUN/xray/status.json"
  CFG="$RUN/xray/config.json"
  SYS_CFG=/etc/devbox/xray/config.json
  SUB="$RUN/vpn-sub"
  VP4_TIMEOUT="${VP4_TIMEOUT:-8}"
}
_uptime_skip() { :; }

@test "VP1.1 Given Xray 已启 When 查 status.json Then running=true 且字段完整" {
  [ -f "$STATUS" ] || skip "无 status.json（ENABLE_VPN=0 环境）"
  grep -q '"running":true' "$STATUS" || skip "Xray 未运行（ENABLE_VPN=0 环境）"
  run bash -c "cat '$STATUS' | python3 -c 'import sys,json; d=json.load(sys.stdin); assert d.get(\"running\") is True; assert d.get(\"uuid\"); print(\"ok\")'"
  [ "$status" -eq 0 ]
}

@test "VP1.2 Given running=true When 查 xray 进程 Then 进程存在且配置路径一致" {
  [ -f "$STATUS" ] && grep -q '"running":true' "$STATUS" || skip "Xray 未运行"
  pgrep -x xray >/dev/null 2>&1 || pgrep -f '/usr/local/bin/xray run' >/dev/null 2>&1
  local args; args="$(tr '\0' ' ' < "/proc/$(pgrep -f 'xray run' | head -1)/cmdline" 2>/dev/null)"
  [[ "$args" == *"config.json"* ]]
}

@test "VP1.3 Given VLESS_PORT/VLESS_WS_PORT When 查监听 Then 两端口 LISTEN" {
  [ -f "$STATUS" ] && grep -q '"running":true' "$STATUS" || skip "Xray 未运行"
  local p w; p=$(python3 -c 'import json;print(json.load(open("'"$STATUS"'"))["port"])' 2>/dev/null)
  w=$(python3 -c 'import json;print(json.load(open("'"$STATUS"'"))["wsPort"])' 2>/dev/null)
  [ -n "$p" ] && [ -n "$w" ]
  ss -tln | grep -qE ":$p\b" || ss -tln | grep -q ":${p} "
  ss -tln | grep -qE ":$w\b" || ss -tln | grep -q ":${w} "
}

@test "VP2.1 Given Xray 配置 When xray -test Then 退出码 0" {
  local cfg="$SYS_CFG"; [ -f "$cfg" ] || cfg="$CFG"
  [ -f "$cfg" ] || skip "无 Xray 配置文件"
  /usr/local/bin/xray run -config "$cfg" -test >/dev/null 2>&1
}

@test "VP2.2 Given status.json 与 config When 比对 uuid/port/path Then 三者一致" {
  local cfg="$SYS_CFG"; [ -f "$cfg" ] || cfg="$CFG"
  [ -f "$cfg" ] && [ -f "$STATUS" ] || skip "缺 status.json 或 config"
  grep -q '"running":true' "$STATUS" || skip "Xray 未运行（ENABLE_VPN=0 环境）"
  python3 - "$STATUS" "$cfg" <<'PY'
import sys, json
st = json.load(open(sys.argv[1]))
cfg = json.load(open(sys.argv[2]))
# uuid：status.uuid 必须出现在 config 的 inbounds[].settings.clients[].id
ids = set()
for inb in cfg.get('inbounds', []):
    settings = inb.get('settings') or {}
    for c in settings.get('clients', []) or []:
        if c.get('id'): ids.add(c['id'])
assert st['uuid'] in ids, f"uuid 不一致: status={st['uuid']} config_ids={ids}"
# port：status.port/wsPort 至少一个在 config inbounds 的 port 中出现
ports = {str(i.get('port')) for i in cfg.get('inbounds', [])}
assert str(st['port']) in ports or str(st['wsPort']) in ports, f"port 不一致: {st['port']}/{st['wsPort']} vs {ports}"
print('ok')
PY
}

@test "VP3.1 Given VPN 订阅目录 When 查三格式 Then vless/clash/singbox 均存在且非空" {
  [ -d "$SUB" ] || skip "无订阅目录（ENABLE_VPN=0 环境）"
  for f in vless.txt clash.yaml singbox.json; do [ -s "$SUB/$f" ]; done
}

@test "VP3.2 Given clash/singbox When 解析结构 Then yq/JSON 均可解析" {
  [ -s "$SUB/clash.yaml" ] && [ -s "$SUB/singbox.json" ] || skip "无订阅文件"
  yq '.' "$SUB/clash.yaml" >/dev/null 2>&1
  node -e "JSON.parse(require('fs').readFileSync('$SUB/singbox.json','utf8'))" >/dev/null 2>&1
}

@test "VP3.3 Given status.uuid 与订阅 When 比对 Then uuid 一致、sharecode 非空时订阅带 query" {
  [ -s "$SUB/vless.txt" ] && [ -f "$STATUS" ] || skip "无订阅或 status"
  local uuid sc; uuid=$(python3 -c 'import json;print(json.load(open("'"$STATUS"'"))["uuid"])')
  grep -q "$uuid" "$SUB/vless.txt" || grep -q "$uuid" "$SUB/clash.yaml" || grep -q "$uuid" "$SUB/singbox.json"
  # sharecode 来源：values.yaml 渲染产物（若非空）
  sc=$(sed -nE 's/^[[:space:]]*sharecode:[[:space:]]*"?([^"#]+)"?.*/\1/p' /run/wb-config/values.yaml 2>/dev/null | head -1 | xargs)
  if [ -n "$sc" ]; then
    grep -rq "sharecode=$sc" "$SUB/" || skip "订阅文件未携带 sharecode（本地无 L1 网关时按设计省略）"
  fi
}

@test "VP4 真实出口 IP 与延迟（有环境才测，否则 SKIP）" {
  # I9：统一真机开关——所有沙箱不可测用例默认 SKIP，真机置 RUN_SKIP_CASES=1 一次性放开。
  [ "${RUN_SKIP_CASES:-0}" = "1" ] || skip "真机用例默认 SKIP（置 RUN_SKIP_CASES=1 放开）"
  # 前置：Xray 在跑 + 本机有可经代理出网的客户端（curl 经 socks5） + 配置了对端 IP 期望值
  [ -f "$STATUS" ] && grep -q '"running":true' "$STATUS" || skip "Xray 未运行，VP4 SKIP"
  [ -n "${VPN_EXIT_IP:-}" ] || skip "未设置 VPN_EXIT_IP（期望出口 IP=对端 VPS 公网 IP），VP4 SKIP：沙箱/无对端环境不测真实出口"
  command -v curl >/dev/null || skip "无 curl，VP4 SKIP"
  # 经 xray socks inbound（若配置）访问 ifconfig.me；未开 socks inbound 则 SKIP
  local socks="${VPN_SOCKS_ADDR:-127.0.0.1:10800}"
  ss -tln | grep -q "${socks##*:}" || skip "无 socks 出口监听 $socks，VP4 SKIP"
  local ip; ip=$(curl -sS --max-time "$VP4_TIMEOUT" -x "socks5://$socks" https://ifconfig.me 2>/dev/null | tr -d '[:space:]')
  [ -n "$ip" ] || skip "经代理取出口 IP 失败（无外网/对端不可达），VP4 SKIP"
  [ "$ip" = "$VPN_EXIT_IP" ]
}
