#!/usr/bin/env bats
# mcp-suite · 容器级冒烟（CI 与本地共用；需先起容器 mcp-suite-ci，挂 CI fixture YAML）
# 口径（v0.3 定稿）：假凭证（非指纹形态 ci.invalid）只断言「连接建立+返回结构」——
# 容器存活、/healthz、未知路由 404、每端点 MCP initialize/tools_list 握手。
# 业务级真实读（issue/PR/Jira 查询）需真实站点凭证，归部署侧人工验收。

T_URL="http://127.0.0.1:8888"

wait_up() {  # 容器内 caddy 就绪（≤40s）
  for _ in $(seq 1 40); do
    curl -sf -o /dev/null "$T_URL/healthz" && return 0
    sleep 1
  done
  return 1
}

@test "容器存活（重启未崩溃）" {
  run wait_up
  [ "$status" -eq 0 ]
  docker inspect -f '{{.State.Running}}' mcp-suite-ci | grep -q true
}

@test "健康检查 /healthz 返回 ok" {
  run curl -sf "$T_URL/healthz"
  [ "$status" -eq 0 ]
  echo "$output" | grep -q "ok"
}

@test "未知路由返回 404（兜底生效）" {
  code="$(curl -s -o /dev/null -w '%{http_code}' "$T_URL/mcp/nonexistent")"
  [ "$code" = "404" ]
}

@test "MCP 握手：gerrit-site-a initialize 返回 JSON-RPC 协议版本" {
  body='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"ci","version":"0"}}}'
  out="$(curl -sf -X POST "$T_URL/mcp/gerrit-site-a" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d "$body")"
  echo "$out" | grep -q '"jsonrpc"'
  echo "$out" | grep -qE '"protocolVersion"|"serverInfo"'
}

@test "MCP 握手：atlassian-site-a initialize 返回响应" {
  body='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"ci","version":"0"}}}'
  out="$(curl -sf -X POST "$T_URL/mcp/atlassian-site-a" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d "$body")"
  echo "$out" | grep -q '"jsonrpc"'
}

@test "MCP 握手：github-site-a initialize 返回响应" {
  body='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"ci","version":"0"}}}'
  out="$(curl -sf -X POST "$T_URL/mcp/github-site-a" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d "$body")"
  echo "$out" | grep -q '"jsonrpc"'
}

@test "MCP 握手：jenkins-site-b initialize 返回响应（多实例第二站）" {
  body='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"ci","version":"0"}}}'
  out="$(curl -sf -X POST "$T_URL/mcp/jenkins-site-b" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d "$body")"
  echo "$out" | grep -q '"jsonrpc"'
}

@test "gerrit tools/list 返回工具清单（结构非空）" {
  body='{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'
  out="$(curl -sf -X POST "$T_URL/mcp/gerrit-site-a" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d "$body")"
  echo "$out" | grep -q '"tools"'
}

@test "jenkins tools/list 返回工具清单（结构非空）" {
  body='{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'
  out="$(curl -sf -X POST "$T_URL/mcp/jenkins-site-b" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d "$body")"
  echo "$out" | grep -q '"tools"'
}
