#!/usr/bin/env bash
# T-S1 端口占用检测单测（宿主 bash 直跑，不依赖 docker）
set -u
cd /tmp/wt-ts1
source common/deploy/installer-lib.sh
PASS=0; FAIL=0
chk(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); echo "PASS: $1"; else FAIL=$((FAIL+1)); echo "FAIL: $1 (got=$2 want=$3)"; fi }

# 1) 空闲端口判定（18888 未占用 → return 0）
ins_port_in_use 18888; chk "ins_port_in_use 空闲端口 18888 判未占用" "$?" "1"

# 2) 占用 18888 后判定（python3 监听，容器内亦可用）
python3 -c 'import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(("0.0.0.0",18888)); s.listen(1); time.sleep(60)' &
LISTEN_PID=$!
sleep 1
ins_port_in_use 18888; chk "ss 口径检测到 18888 占用" "$?" "0"

# 3) /dev/tcp 口径独立验证
(exec 3<>/dev/tcp/127.0.0.1/18888) 2>/dev/null && TCP_UP=0 || TCP_UP=1
chk "dev/tcp 口径可达占用端口" "$TCP_UP" "0"
(exec 3<>/dev/tcp/127.0.0.1/18889) 2>/dev/null && TCP_UP2=0 || TCP_UP2=1
chk "dev/tcp 口径空闲端口不可达" "$TCP_UP2" "1"

# 4) ins_port_conflict：占用时 return 1 且锚点文案出现
OUT=$(ins_port_conflict port 18888 TEST_PORT 2>&1); RC=$?
echo "$OUT" | grep -q "端口 18888 已被占用"
chk "锚点文案「端口 18888 已被占用」出现" "$?" "0"
chk "ins_port_conflict 占用返回 1" "$RC" "1"

# 5) --force-port 跳过：INS_FORCE_PORT=1 时占用也放行
INS_FORCE_PORT=1
ins_port_conflict port 18888 TEST_PORT >/dev/null 2>&1; chk "--force-port 时占用端口放行" "$?" "0"
INS_FORCE_PORT=0

# 6) 非 port 类问项不受检测
ins_port_conflict text "abc" TEST_X >/dev/null 2>&1; chk "非端口类问项跳过检测" "$?" "0"

# 7) 多实例端口段 base+递增：9102（18888 占用无关，但 9101/9102 空闲 → 放行）
ins_port_conflict port0 9101 TEST_INSTANCES >/dev/null 2>&1; chk "port0 base 9101 空闲放行" "$?" "0"

kill "$LISTEN_PID" 2>/dev/null; wait "$LISTEN_PID" 2>/dev/null
echo "=== 单测结果 PASS=$PASS FAIL=$FAIL ==="
exit "$FAIL"
