#!/usr/bin/env bats
# mcp-suite 容器冒烟（CI 口径 = 容器级验证 12 断言）
# 前置：test job 已用 CI fixture 启动容器 mcp-suite-ci，宿主映射 18888:8888
B="http://127.0.0.1:18888"

mcp() { # mcp <route> <json>：streamable HTTP 握手请求（SSE 流式响应）
  curl -s -N --max-time 15 -X POST "$B/mcp/$1" \
    -H 'Content-Type: application/json' \
    -H 'Accept: application/json, text/event-stream' \
    -d "$2"
}

@test "容器存活" {
  docker ps --filter name=mcp-suite-ci --filter status=running | grep -q mcp-suite-ci
}

@test "healthz 返回 ok" {
  result="$(curl -s "$B/healthz")"
  [[ "$result" == *"ok"* ]]
}

@test "未知路由 404 兜底" {
  code="$(curl -s -o /dev/null -w '%{http_code}' "$B/mcp/nope")"
  [[ "$code" == "404" ]]
}

@test "gerrit MCP 握手" {
  result="$(mcp gerrit-site-a '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"ci","version":"0"}}}')"
  [[ "$result" == *"serverInfo"* ]]
}

@test "atlassian MCP 握手" {
  result="$(mcp atlassian-site-a '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"ci","version":"0"}}}')"
  [[ "$result" == *"Atlassian MCP"* ]]
}

@test "github MCP 握手" {
  result="$(mcp github-site-a '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"ci","version":"0"}}}')"
  [[ "$result" == *"serverInfo"* ]]
}

@test "jenkins 多实例握手" {
  result="$(mcp jenkins-site-b '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"ci","version":"0"}}}')"
  [[ "$result" == *"serverInfo"* ]]
}

@test "gerrit tools/list" {
  result="$(mcp gerrit-site-a '{"jsonrpc":"2.0","id":2,"method":"tools/list"}')"
  [[ "$result" == *"tools"* ]]
}

@test "atlassian tools/list" {
  result="$(mcp atlassian-site-a '{"jsonrpc":"2.0","id":3,"method":"tools/list"}')"
  [[ "$result" == *"tools"* ]]
}

@test "github tools/list" {
  result="$(mcp github-site-a '{"jsonrpc":"2.0","id":4,"method":"tools/list"}')"
  [[ "$result" == *"tools"* ]]
}

@test "jenkins-b tools/list" {
  result="$(mcp jenkins-site-b '{"jsonrpc":"2.0","id":5,"method":"tools/list"}')"
  [[ "$result" == *"tools"* ]]
}
