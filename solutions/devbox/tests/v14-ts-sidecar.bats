#!/usr/bin/env bats
# =============================================================================
# v14.bats —— v14 RF（D1–D9）：sidecar 拓扑 / TS 服务发现 / 首页 4 卡渲染
# 运行：tests/run-tests.sh <容器> v14-ts-sidecar.bats（容器内执行）。
# 容器内无 docker/compose，拓扑口径以「共享 netns 痕迹」+「生成器产物」验证；
# 宿主侧 compose 渲染由 develop/devbox/local/tests/local.bats 与 CI validate 覆盖。
# =============================================================================
setup() {
  RUN_DIR="${RUN_DIR:-/run/devbox}"
  PERSIST="${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}"
  GEN="${DEVBOX_ROOT:-/opt}/tools/runtime/gen-homepage-yaml.sh"
  [ -f "$GEN" ] || GEN="$(find / -path '*/tools/runtime/gen-homepage-yaml.sh' -not -path '/proc/*' 2>/dev/null | head -1)"
}

# ---------- RF-TS 系列（sidecar 拓扑 / 服务发现） ----------

@test "RF-TS1 Given sidecar 共享网络栈 When 查 tailscale0 Then 接口存在且为 100.x（未接入则 SKIP）" {
  ip link show tailscale0 >/dev/null 2>&1 || skip "tailscale0 未出现（devbox-ts 未上线，SKIP 不谎报）"
  ip -4 addr show tailscale0 | grep -qE 'inet 100\.' || {
    skip "tailscale0 无 100.x（TS 认证未完成）"
  }
}

@test "RF-TS2 Given TS 上线 When 查服务发现产物 Then ts-hosts 含 IPv4 且 MagicDNS 反查已落盘（未就绪则 SKIP）" {
  [ -s "$RUN_DIR/dsh/ts-hosts.done" ] || skip "TS 服务发现未完成（70-tailscale 未跑完）"
  grep -qE '^100\.[0-9]+\.[0-9]+\.[0-9]+$' "$RUN_DIR/dsh/ts-hosts"
  grep -qvE '^100\.' "$RUN_DIR/dsh/ts-hosts"
}

@test "RF-TS3 Given devbox 容器 When 查自身网络命名空间 Then 无独立 tailscaled 进程（v14：TS 归 sidecar）" {
  ! pgrep -x 'tailscaled' >/dev/null   # -x 精确匹配，避免 bats 自身 cmdline 自匹配误报
}

@test "RF-TS4 Given 镜像瘦身 When 查二进制 Then 主镜像不含 tailscale{,d} 与 magpie（剥离断言）" {
  ! command -v tailscale >/dev/null
  ! command -v tailscaled >/dev/null
  [ ! -x /magpie ]
}

# ---------- RF-HP 系列（首页 4 卡渲染） ----------

@test "RF-HP1 Given 四类 host 就绪 When 渲染 Then services.yaml 含 4 张链路卡且卡内含全部服务" {
  [ -n "$GEN" ] || skip "gen-homepage-yaml.sh 不在镜像内"
  TMPD="$(mktemp -d)"
  HOMEPAGE_CONFIG_DIR="$TMPD" RUN_DIR="$RUN_DIR" WB_SECRET_PERSIST_DIR="$PERSIST" \
    ENABLE_DSH=1 ENABLE_MAGPIE=1 WEB_PORT=8000 \
    PUBLIC_HOST="test.apps.workbuddy.host" SHARECODE=sc1 DEV_PASSWORD=pw1 \
    bash "$GEN"
  local f="$TMPD/services.yaml"
  for card in "主机局域网 (LAN)" "Tailscale IPv4" "Tailscale 域名 (HTTPS)" "Workbuddy 发布域名"; do
    grep -q "^- ${card}:" "$f"
  done
  for svc in "登录门" "Web 终端" "文件共享" "DSH" "Magpie"; do
    grep -q "^    - ${svc}:" "$f"
  done
  grep -q '口令 pw1' "$f"
  rm -rf "$TMPD"
}

@test "RF-HP2 Given 无 TS 且无发布域名 When 渲染 Then 空链路卡不占位（缺省渲染只出 LAN 卡）" {
  [ -n "$GEN" ] || skip "gen-homepage-yaml.sh 不在镜像内"
  TMPD="$(mktemp -d)"; RUNT="$(mktemp -d)"; PRT="$(mktemp -d)"
  HOMEPAGE_CONFIG_DIR="$TMPD" RUN_DIR="$RUNT" WB_SECRET_PERSIST_DIR="$PRT" \
    ENABLE_DSH=0 ENABLE_MAGPIE=0 WEB_PORT=8000 bash "$GEN"
  ! grep -q 'Tailscale' "$TMPD/services.yaml"
  ! grep -q '发布域名' "$TMPD/services.yaml"
  grep -q '^    - 登录门:' "$TMPD/services.yaml"
  rm -rf "$TMPD" "$RUNT" "$PRT"
}
