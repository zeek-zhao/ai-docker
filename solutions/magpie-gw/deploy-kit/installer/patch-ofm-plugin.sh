#!/usr/bin/env bash
# =============================================================================
# patch-ofm-plugin.sh —— our-free-model 插件 upstream 缺陷补丁（幂等）
# 2026-12-11 214 部署实测：插件 attach 模式下两个 upstream 缺陷导致
#   缺陷A live-service.mjs attachLiveService 返回对象缺 base 字段 →
#         attachedCommand 以 origin: state.base 发送 → header 变字符串
#         "undefined" → 服务端 structuralRejection 判定非法来源 → HTTP 403
#         （报错文案：内置服务管理请求失败（HTTP 403））
#   缺陷B managed-runtime.mjs admit 依赖 channels/rpc model.list/account.list，
#         standalone 服务这两个 RPC 恒返回空 → 恒 404
#         （报错文案：模型不存在、已停用或没有可用账号）
# 修复：A 返回对象补 base；B admit 改用 attach 时缓存的 session.routable 判定。
# 用法：patch-ofm-plugin.sh [容器名]（默认 magpie-gw；需在能 docker exec 的环境执行）
# =============================================================================
set -u
CT="${1:-magpie-gw}"
BASE=/data/plugins/node_modules/magpie-our-free-model/src

docker exec -u 0 "$CT" test -f "$BASE/live-service.mjs" || { echo "[patch] 容器 $CT 无 our-free-model 插件，跳过"; exit 0; }

# 补丁A：attachLiveService 返回对象补 base 字段
if docker exec -u 0 "$CT" grep -q "^    base,$" "$BASE/live-service.mjs"; then
  echo "[patch-A] 已应用，跳过"
else
  docker exec -u 0 "$CT" sed -i 's|^    url: base,$|    url: base,\n    base,|' "$BASE/live-service.mjs"
  docker exec -u 0 "$CT" grep -q "^    base,$" "$BASE/live-service.mjs" \
    && echo "[patch-A] live-service.mjs 已补 base 字段" \
    || { echo "[patch-A] 失败：未找到锚点 url: base"; exit 1; }
fi

# 补丁B：admit 改用 session.routable（替换 channels/rpc 空判定块）
if docker exec -u 0 "$CT" grep -q "return session.routable.has(local);" "$BASE/managed-runtime.mjs"; then
  echo "[patch-B] 已应用，跳过"
else
  docker exec -i -u 0 "$CT" python3 - "$BASE/managed-runtime.mjs" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
old = """    const provider = model.slice(0, model.indexOf('/'));
    const [models, accounts] = await Promise.all([
      (await call('channels/rpc', { method: 'model.list', payload: { provider } })).json(),
      (await call('channels/rpc', { method: 'account.list', payload: { provider } })).json(),
    ]);
    const rows = models?.value?.models ?? [];
    return accounts?.value?.accounts?.some(account => account.enabled !== false) === true
      && rows.some(row => row.id === model && !row.disabled && !row.dead);"""
new = """    const local = model.includes('/') && session.routable.has(model.slice(model.indexOf('/') + 1))
      ? model.slice(model.indexOf('/') + 1) : model;
    return session.routable.has(local);"""
assert old in s, 'patch-B anchor not found'
open(p, 'w').write(s.replace(old, new))
print('patched-B')
PYEOF
  docker exec -u 0 "$CT" grep -q "return session.routable.has(local);" "$BASE/managed-runtime.mjs" \
    && echo "[patch-B] managed-runtime.mjs admit 已改用 routable" \
    || { echo "[patch-B] 失败"; exit 1; }
fi

# 语法校验
docker exec -u 0 "$CT" node --check "$BASE/live-service.mjs" || exit 1
docker exec -u 0 "$CT" node --check "$BASE/managed-runtime.mjs" || exit 1
echo "[patch] 语法校验通过；如服务已运行请重启容器使补丁生效（docker restart $CT）"

# 冒烟验证（--smoke）：重启后确认 OFM standalone 存活（health OK 即通过；
# 完整模型链路由 tests/live.bats 覆盖——/v1/models 需带 key，补丁脚本不持有凭据）
if [ "${2:-}" = "--smoke" ]; then
  docker restart "$CT" >/dev/null
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    sleep 6
    if docker exec "$CT" curl -sf http://127.0.0.1:18900/health >/dev/null 2>&1; then
      echo "[smoke] OK：OFM standalone health 通过"; exit 0
    fi
  done
  echo "[smoke] 失败：补丁后 standalone 未存活，请检查上游版本兼容性"; exit 1
fi
