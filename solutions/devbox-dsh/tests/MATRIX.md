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
| 浏览器 E2E（容器服务） | CI `e2e-browser` job（tools/runtime/e2e-browser.mjs B1~B11，26 断言） | Playwright |
| 门户侧 E2E | `develop/devbox/workbuddy/tests/browser-e2e.py`（本地/真机） | CI portal-acceptance（手动触发） |
| 真机逐项勾选 | `tests/REAL-HOST.md` | 每个 SKIP 用例所需 env/预期结果/命令 |

## 测试用例复用说明（EXEC-HANDOFF-R36R37 M4.2）

**用例清单（2026-12-09 核对）**
- bats：13 个文件 / 147 个 `@test` 用例——
  `solutions/devbox/tests/`：smoke(44) entry-matrix(23) policy(11) vpn(9) v13-seeding-watermark(8) ts-lan(7) mounts(5) dsh(6) magpie(6) v14-ts-sidecar(6) v17-dsh-bridge(6)；
  `solutions/devbox/install/tests/install.bats`(10)；`develop/devbox/local/tests/local.bats`(6)。
  入口：宿主 `./tests/run-tests.sh [用例...]`（默认 10 个容器内文件，bats 为镜像内置）。
- 迁移注记（GAP-02 · 2026-12-15）：`ts-lan.bats`(7) 现行唯一副本在 `solutions/devbox-gw/tests/ts-lan.bats`
  （随 TS-04 git mv 迁入，用例内容未变）；本方案默认容器矩阵已移除该件，现行默认 9 文件。
  上行 13 文件/147 用例为迁移前历史清点数字，不随本次迁移改写。
- 浏览器 E2E：`solutions/devbox/tools/runtime/e2e-browser.mjs`（B1 登录+首页三卡 / B2 /term/ / B3 /file-share/ / B4 /dsh/ token 免登 / B5 /magpie/?k= / B6 /console/ / B7 /sso-ticket JSON / B8 SSO 跨入口换票 / B9–B11 RF-007 桥接与权限），三入口 × 全用例，共 26 断言。
- 门户 E2E：`develop/devbox/workbuddy/tests/browser-e2e.py`。

**入口清单（三入口 × 7 服务，均 https://<入口>:9999）**
| 入口 | 地址 |
|---|---|
| LAN | `https://10.22.67.213:9999` |
| Tailscale IPv4 | `https://100.96.211.21:9999` |
| MagicDNS | `https://devbox-rsz-ed-svr146-1ba2d7.tail0b7621.ts.net` |

每入口 7 服务：登录门 → 首页 3 卡 → Web 终端(/term/) → 文件共享(/file-share/) → 系统视图(/sys-share/) → DSH(/dsh/?token=) → Magpie(/magpie/?k=) → 控制台(/console/)；外加 B8 SSO 换票与 B9–B11 桥接断言。

**凭证来源**：一律读 `solutions/devbox/deploy-state.yaml`（本地文件，不入仓库）；网页登录 dev / DEV_PASSWORD，系统视图口令为 SYS_PASSWORD 持久化文件值；禁止把明文凭据写进本文档或任何入库文件。

**运行命令**
```bash
# bats 全量（宿主，容器名默认 devbox）
./tests/run-tests.sh
# 浏览器 E2E（node + playwright，按 deploy-state.yaml 注入入口/凭据）
node tools/runtime/e2e-browser.mjs
```

**浏览器 MCP 人工 checklist（自动化之外的目视项，含 ttyd 六项验收）**
1. 打开 /term/ 即见提示符（无需敲键，zsh -li 生效）；
2. `pwd` 输出 /home/dev；`clear`/`ls` 正常；
3. 选中文字 **Ctrl+Shift+C 复制** → **Ctrl+Shift+V 粘贴**回显一致（首次弹剪贴板权限需允许；ttyd 前端走 Clipboard API，全站 https 已满足 secure context）；
4. 断开重连提示正常；
5. 首页三卡链接逐一点击可直达（卡 4「Workbuddy 发布域名」在无发布域名部署上应**不存在**，见 P2）；
6. DSH/Magpie 直开链接换票免登成功。
