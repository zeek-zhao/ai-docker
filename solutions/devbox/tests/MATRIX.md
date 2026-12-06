# 服务 × 入口 1v1 矩阵对照表（T5）

> v10 交付物 · 每个组合要么有断言（✅ 用例号），要么显式 SKIP 并写明缺失 env（⏭），
> 不存在"测没测答不上来"的格子。

| 服务 | 容器 bats（容器内） | 浏览器 E2E | 分享码入口（M4/门户） | TS 100.x（M3） | LAN IP（M2） |
|---|---|---|---|---|---|
| 认证门 | ✅ B3.x + M1-auth | ✅ E1（e2e.mjs） | ✅ browser-e2e.py L1/L2/L3 | ⏭ M3-auth（需 WB_TS_IP/ts-hosts） | ⏭ M2-auth（需 WB_LAN_IP） |
| 导航首页 | ✅ B10.x + M1-home | ✅ E2 | ✅ browser-e2e.py 导航页 | ⏭ M3-home | ⏭ M2-home |
| Web 终端 | ✅ B4.x + M1-term | ✅ E3 | ✅ browser-e2e.py | ⏭ M3-term | ⏭ M2-term |
| 文件共享 | ✅ B5.x + M1-fshare | ✅ E4 | ✅ browser-e2e.py | N/A（同容器内网段直连） | N/A（:8081 不出宿主映射） |
| 系统视图 | ✅ B5/M1-sysview | —（filebrowser 渲染） | — | 同左 | N/A（:9090 不出宿主映射） |
| DSH | ✅ B4.2/B6.x + M1-dsh | ✅ E5（token 链） | ✅（token 换票） | ⏭ M3-dsh（信任链） | ⏭ M2-dsh |
| Magpie | ✅ B7.x + M1-magpie | ✅ E6（?k= 换票） | ✅（?k= 换票） | ⏭ M3-magpie | ⏭ M2-magpie |
| MCP 网关 /v1 | ✅ B8.x + M1-mcp | ✅ E7 | ✅ | N/A（:3425 不出宿主映射） | N/A |
| 监控 /monitor | ⏭ M1-monitor（门户专属） | ✅ browser-e2e.py | ✅ | N/A | ✅（门户域名/公网） |
| VPN 订阅 | ✅ VP3（订阅配置生成） | ✅ browser-e2e.py vpn 页 | ✅ | N/A | ✅ |

## 执行方式

| 层 | 命令 | 说明 |
|---|---|---|
| 容器内矩阵 | `bats /tests/entry-matrix.bats`（或 `run-tests.sh`） | M1 必绿；M2/M3 无 env 时显式 SKIP |
| 浏览器 E2E（容器服务） | CI `e2e-browser` job（e2e.mjs E1~E7） | Playwright |
| 门户侧 E2E | `develop/devbox/workbuddy/tests/browser-e2e.py`（本地/真机） | CI portal-acceptance（手动触发） |
| 真机逐项勾选 | `tests/REAL-HOST.md` | 每个 SKIP 用例所需 env/预期结果/命令 |
