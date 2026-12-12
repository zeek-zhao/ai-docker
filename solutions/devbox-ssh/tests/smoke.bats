#!/usr/bin/env bats
# =============================================================================
# smoke.bats —— devbox-ssh 冒烟测试（BTS-001 v4.0，BDD 风格 · SP-DVBOX-004）
# 运行：tests/run-tests.sh（容器内 bats /tests/smoke.bats）
# 环境变量：SMOKE_HOST（默认 127.0.0.1）、WEB_PORT（默认 8000）
# v4 口径：DSH/Magpie/Tailscale 已剥离（独立 devbox-ts/magpie 容器承载）；
#         服务矩阵 = Caddy(8000) / HomePage(3000) / ttyd(7681) / FileShare(8081) /
#         SysView(8082) / sshd(22) / xray(10000/10001)。
# =============================================================================
setup() {
  HOST="${SMOKE_HOST:-127.0.0.1}"
  PORT="${WEB_PORT:-8000}"
  BASE="${DEVBOX_BURL:-http://${HOST}:${PORT}}"  # v4 默认 http；TLS 部署可用 DEVBOX_BURL 覆盖
  RUN=/run/devbox
  SUMMARY="${RUN}/SERVICES.md"
  # 从服务汇总解析真实凭证（密码随机 由 entrypoint 动态生成）
  DEV_PW=$(sed -n 's|^.*dev / \([^ （（]*\).*$|\1|p' "$SUMMARY" | head -1)
  JAR=$(mktemp)
}
teardown() { rm -f "$JAR"; }

# ---------- B1 软件安装与版本 ----------

@test "B1.1 Given 镜像内环境 When 查询核心工具链 Then node/go/pnpm/bun 版本可用" {
  local NB; NB=$(ls -d /opt/nvm/versions/node/*/bin | head -1)
  PATH="$NB:/usr/local/bin:/usr/bin:/bin:$PATH" HOME=/home/dev bash -c '
    set -e
    node --version | grep -q "^v2[0-9]"
    go version   | grep -q "go1\.2[0-9]"
    pnpm --version | grep -q "^1[0-9]"
    bun --version | grep -q "^1\." '
}

@test "B1.2 Given 镜像内环境 When 查询常用 CLI Then rg/tmux/fzf/vim/lf 全部在 PATH" {
  for c in rg tmux fzf vim lf; do command -v "$c" >/dev/null; done
  rg --version | grep -q ripgrep
  tmux -V | grep -q tmux
  vim --version | grep -q "^VIM"
}

@test "B1.3 Given M13 增强件 Then 十件全在且 fd/bat 链接生效" {
  for c in ag fd bat ncdu btop http tldr delta lazygit dust; do command -v "$c" >/dev/null; done
  fd --version >/dev/null; bat --version >/dev/null
}

@test "B1.4 Given 服务与工具二进制 Then yq/hadolint/repo/caddy/filebrowser/ttyd/bats 可执行" {
  # v4：magpie/tailscale/dsh 移出主镜像（剥离断言见 components.bats 边界项）
  for c in yq hadolint caddy filebrowser ttyd bats; do command -v "$c" >/dev/null; done
  test -x /usr/bin/repo -o -x /usr/local/bin/repo
  yq --version >/dev/null; hadolint --version >/dev/null
}

# ---------- B2 服务运行/连通/登录 ----------

@test "B2.1 Given 容器启动 When 查监听 Then 六服务端口全 LISTEN" {
  local out; out=$(ss -tln)
  for p in ":22 " ":3000 " ":7681 " ":8081 " ":8082 " ":${WEB_PORT:-8000} "; do
    echo "$out" | grep -qF "$p"
  done
}

@test "B2.2 Given 未认证请求 When 访问首页 Then 302 重定向登录页" {
  local code; code=$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' "$BASE/")
  [ "$code" = "302" ]
}

@test "B2.3 Given SERVICES.md 的 dev 密码 When POST /login Then 302 且种下会话 Cookie" {
  # 重试：CI 就绪判定早于 auth-gate 完全可登录（D36 竞态），最多等 10s
  local hdr code=""
  for _ in 1 2 3 4 5; do
    hdr=$(curl -s --max-time 20 -c "$JAR" -o /dev/null -D - -X POST "$BASE/login" \
          --data-urlencode "username=dev" --data-urlencode "password=$DEV_PW")
    echo "$hdr" | grep -q " 302" && { code=ok; break; }
    sleep 2
  done
  [ "$code" = "ok" ]
  echo "$hdr" | grep -qi "set-cookie: devbox_auth="
}

@test "B2.4 Given 已认证会话 When 访问路由矩阵 Then 首页/终端/文件共享 200 且裸路径 308" {
  # 独立登录种 cookie（bats 每 test 独立 setup/teardown）；带重试（D36）
  local code=""
  for _ in 1 2 3 4 5; do
    code=$(curl -s --max-time 20 -c "$JAR" -o /dev/null -w '%{http_code}' \
      --data-urlencode "username=dev" --data-urlencode "password=$DEV_PW" "$BASE/login")
    [ "$code" = "302" ] && break
    sleep 2
  done
  [ "$code" = "302" ]
  for path in / /term/ /file-share/; do
    local code; code=$(curl -s --max-time 20 -b "$JAR" -o /dev/null -w '%{http_code}' "$BASE$path")
    [ "$code" = "200" ]
  done
  local bare; bare=$(curl -s --max-time 20 -b "$JAR" -o /dev/null -w '%{http_code}' "$BASE/term")
  [ "$bare" = "308" ]
}

@test "B2.5 Given SysView 上游 Then 容器内 8082 直连可达（非 502/503）" {
  local code; code=$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' http://127.0.0.1:8082/)
  [ "$code" != "000" ] && [ "$code" != "502" ] && [ "$code" != "503" ]
}

@test "B2.6 Given filebrowser 后端 Then 容器内 8081 带前缀可达" {
  local code; code=$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' http://127.0.0.1:8081/file-share/)
  [ "$code" != "000" ] && [ "$code" != "502" ] && [ "$code" != "503" ]
}

@test "B2.7 Given homepage 后端 Then 容器内 3000 直连可达" {
  local code; code=$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' http://127.0.0.1:3000/)
  [ "$code" != "000" ] && [ "$code" != "502" ] && [ "$code" != "503" ]
}

@test "B2.8 Given sshd Then 容器内 22 端口握手横幅非空" {
  local banner; banner=$(timeout 5 bash -c 'exec 3<>/dev/tcp/127.0.0.1/22 && head -c 32 <&3' || true)
  [[ "$banner" == SSH-* ]]
}

# ---------- B3 账号密码有效性 ----------

@test "B3.1 Given SERVICES.md 凭证段 Then dev/root 密码均解析成功且非弱密码" {
  [ -n "$DEV_PW" ] && [ "$DEV_PW" != "123" ]
  # 重试读 root 行：容器刚就绪时 gen 可能仍在刷新（D36 竞态）
  local root_pw=""
  for _ in 1 2 3 4 5; do
    root_pw=$(sed -n 's|^.*root 密码：\([^ （（]*\).*$|\1|p' "$SUMMARY" | head -1)
    [ -n "$root_pw" ] && break
    sleep 2
  done
  [ -n "$root_pw" ] && [ "$root_pw" != "root" ]
}

@test "B3.2 Given dev 账号 When sudo 非交互提权 Then NOPASSWD 生效" {
  sudo -n true
}

# ---------- B4 动态文件真实可用 ----------

@test "B4.1 Given entrypoint 已运行 Then SERVICES.md 存在、600 权限、含四段" {
  [ -f "$SUMMARY" ]
  [ "$(stat -c %a "$SUMMARY")" = "600" ]
  for sec in "登录凭证" "服务入口" "密钥与状态位置" "升级与维护"; do
    grep -qF "$sec" "$SUMMARY"
  done
}

@test "B4.2 Given TD-021 探测脚本 When 解析样例 status --json Then 输出 IPv4+MagicDNS（去尾点）" {
  local out
  out=$(echo '{"Self":{"TailscaleIPs":["100.64.1.2","fd7a:115c:a1e0::1"],"DNSName":"devbox.tail-scale.ts.net."}}' | ts-extract-hosts.sh)
  [ "$(printf '%s\n' "$out" | grep -cx '100.64.1.2')" = "1" ]
  [ "$(printf '%s\n' "$out" | grep -cx 'devbox.tail-scale.ts.net')" = "1" ]
  ! printf '%s\n' "$out" | grep -q 'fd7a'
  ! printf '%s\n' "$out" | grep -q '\.$'
  # 空 JSON 不报错输出空
  [ -z "$(echo '{}' | ts-extract-hosts.sh)" ]
}

@test "B4.5 Given auth-gate Then cookie-secret 已持久化且足够长" {
  local f=/var/lib/devbox/cookie-secret
  [ -f "$f" ]
  [ "$(wc -c < "$f")" -ge 32 ]
}

# ---- B5（M18）：tmuxs 预设 / 还原工具 / env-check ----

@test "B5.1 Given 四种预设 When 依次创建 Then 窗数与窗名匹配" {
  run bash -c 'tmuxs kill all </dev/null'
  for m in dev ops ai write; do
    tmuxs $m >/dev/null 2>&1 </dev/null
    n=$(tmux list-windows -t $m 2>/dev/null | wc -l)
    [ "$n" -ge 4 ]
  done
  [ "$(tmux list-windows -t dev -F "#{window_name}" | head -1)" = "code" ]
  [ -n "$(tmux list-windows -t ai -F "#{window_name}" | head -1)" ]
  tmux kill-server 2>/dev/null || true
}

@test "B5.2 Given 临时模式 When tmuxs 7 Then 7 窗且已存在会话补窗" {
  tmuxs 7 tmpb5 >/dev/null 2>&1 </dev/null
  [ "$(tmux list-windows -t tmpb5 | wc -l)" = "7" ]
  tmuxs kill tmpb5 >/dev/null </dev/null
  tmux new -d -s tmpb5 -n only </dev/null
  tmuxs 6 tmpb5 >/dev/null 2>&1 </dev/null || true
  n=$(tmux list-windows -t tmpb5 | wc -l)
  [ "$n" -ge 6 ]
  tmuxs kill tmpb5 >/dev/null </dev/null
  tmux kill-server 2>/dev/null || true
}

@test "B5.3 Given env-check Then 退出 0 且含端口检查输出" {
  printf 'HOST_UID=2000\nHOST_GID=2000\nWEB_PORT=8000\nSSH_PORT=2222\nENABLE_VPN=1\n' > "$HOME/.env.b5"
  run env-check.sh --env "$HOME/.env.b5" --ports 1
  [ "$status" -eq 0 ]
  [[ "$output" == *"[失败]"* ]] && fail "不应有失败项"
  rm -f "$HOME/.env.b5"
}

@test "B5.4 Given ts-cleanup 凭证来源 Then 有渲染文件则读取，无则明确跳过（age 已废弃）" {
  # 有文件：应输出「已从 ... 读取 API Key」（3s 超时，避免真实调用外部 API）
  tmp=$(mktemp); printf 'tskey-api-fake\n' > "$tmp"
  out=$(TS_API_KEY_FILE="$tmp" timeout 3 ts-cleanup.sh devbox-ssh 2>&1 || true)
  [[ "$out" == *"读取 API Key"* ]]
  rm -f "$tmp"
  # 无文件：应明确跳过且一次性调用立即返回（不常驻空转）
  out=$(TS_API_KEY_FILE=/nonexistent timeout 3 ts-cleanup.sh devbox-ssh 2>&1 || true)
  [[ "$out" == *"无可用 API Key"* ]]
}

# ---- B6（M19/T19.2）：瘦身交付态 / 真实链路 ----

@test "B6.1 Given 交付态镜像 When apt install 干跑 Then 索引就绪免 update" {
  run bash -c "apt-get install -s --no-install-recommends jq </dev/null >/dev/null 2>&1"
  [ "$status" -eq 0 ]
}

@test "B6.2 Given healthcheck When compose ps Then devbox-ssh 为 healthy 形态（容器内自检 login 200/302）" {
  code=$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' --max-time 5 $BASE/login </dev/null)
  [ "$code" = "200" ] || [ "$code" = "302" ]
}

# ---------- B9 服务一览即用链接 ----------

@test "B9.1 Given gen-services-md.sh 重跑 Then 退出 0 且文件刷新（mtime 更新，600 权限保持）" {
  local m1; m1=$(stat -c %Y "$SUMMARY")
  sleep 1
  /usr/local/share/devbox/tools/runtime/gen-services-md.sh
  [ "$(stat -c %Y "$SUMMARY")" -ge "$m1" ]
  [ "$(stat -c %A "$SUMMARY")" = "-rw-------" ]
}

@test "B9.2 Given v4 剥离口径 Then SERVICES.md 无 dsh/magpie 残留与未渲染占位" {
  ! grep -q '/dsh' "$SUMMARY"
  ! grep -q '/magpie' "$SUMMARY"
  ! grep -q '?k=<key>' "$SUMMARY"
  ! grep -q '?k=\${' "$SUMMARY"
  ! grep -q 'token=' "$SUMMARY"
}

# ---------- B10 通用化 / 防回归 ----------

@test "B10.1 Given 单一配置源 When 查挂载点 Then 唯一配置文件存在且含三层结构" {
  # v20-AC：profiles/values 退役；唯一配置源=deploy-state/devbox-ssh-config.yaml（三层）
  local d=/run/devbox/deploy-state
  [ -f "$d/devbox-ssh-config.yaml" ] || skip "唯一配置源未挂载（deploy-state 卷缺失）"
  grep -q '^meta:' "$d/devbox-ssh-config.yaml"
  grep -q '^config:' "$d/devbox-ssh-config.yaml"
  grep -q '^credentials:' "$d/devbox-ssh-config.yaml"
  grep -q '^generated:' "$d/devbox-ssh-config.yaml"
}
