# =============================================================================
# live.bats —— M3 真实链路用例（宿主机跑；CI 设 SKIP_LIVE=1 跳过）
# 需求方口径（m12452）：仅真机执行并出报告；此处断言四条真实链路。
# =============================================================================
setup() {
  cd "$(dirname "$BATS_TEST_FILENAME")/.."
  [ "${SKIP_LIVE:-0}" = "1" ] && skip "SKIP_LIVE=1（离线环境）"
  local f=deploy/deploy-state.yaml
  [ -f "$f" ] || skip "缺少 deploy/deploy-state.yaml"
  GWKEY=$(grep -E '^[[:space:]]*gateway_key:' "$f" | head -1 | sed -E 's/.*gateway_key:[[:space:]]*//; s/["'\'']//g; s/[[:space:]]*#.*//')
}

@test "LAN 8000 面板 401（未带 Key 被拒）" {
  run curl -sk --noproxy '*' -o /dev/null -w '%{http_code}' https://10.22.67.213:8000/
  [ "$output" = "401" ]
}

@test "LAN 8000 /v1/models 带 gateway_key 200" {
  run curl -sk --noproxy '*' -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $GWKEY" https://10.22.67.213:8000/v1/models
  [ "$output" = "200" ]
}

@test "TS IPv4 /v1/models 带 gateway_key 200" {
  run curl -sk --noproxy '*' -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $GWKEY" https://100.91.201.123/v1/models
  [ "$output" = "200" ]
}

@test "TS 域名 /v1/models 带 gateway_key 200" {
  run curl -sk --noproxy '*' -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $GWKEY" https://magpie-ts/v1/models
  [ "$output" = "200" ]
}

@test "错误 Key 被拒（/v1/chat/completions 401）" {
  run curl -sk --noproxy '*' -o /dev/null -w '%{http_code}' \
    -X POST -H "Authorization: Bearer wrong-key-should-fail" -H "Content-Type: application/json" \
    -d '{"model":"our-free-model/kilo-auto/free","messages":[]}' \
    https://10.22.67.213:8000/v1/chat/completions
  [ "$output" = "401" ]
}

@test "模型真实对话返回 content" {
  run curl -sk --noproxy '*' -X POST https://10.22.67.213:8000/v1/chat/completions \
    -H "Authorization: Bearer $GWKEY" -H "Content-Type: application/json" \
    -d '{"model":"our-free-model/kilo-auto/free","messages":[{"role":"user","content":"reply OK"}],"max_tokens":8}'
  echo "$output" | grep -q '"finish_reason"'
  [ "$status" -eq 0 ]
}
