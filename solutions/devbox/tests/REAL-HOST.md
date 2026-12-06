# REAL-HOST.md —— 真机验收执行清单（T6）

> v10 交付物。CI/容器内无法覆盖的 SKIP 用例，在真机逐条勾选执行。
> 每条列出：所需 env、执行命令、预期结果。**全部勾完才允许声称真机验收通过。**
> TS 真机验收前置：`bash solutions/devbox/tests/ts/run-ts-tests.sh --offline` 全绿（§9.10）。

## 0. 环境准备

| env | 说明 | 获取方式 |
|---|---|---|
| `WB_LAN_IP` | 宿主局域网 IP（如 192.168.1.10） | `ip route get 1.1.1.1` 的 src |
| `WB_TS_IP` | 本机 tailnet 100.x 地址 | `tailscale ip -4` |
| `WB_SHARECODE` | workbuddy 分享码 | portal credentials.json / values.yaml `gateway.sharecode` |
| `TAILSCALE_API_KEY` | 管理台 API token（孤儿清理验收用） | Tailscale 管理台 → Settings → Keys |
| `RUN_SKIP_CASES=1` | ts-lan.bats TL6/TL7 真机开关 | export |

## 1. TS 机器名真机验收（§11 交付物 3：改名前后 tailnet 设备对比）

| # | 步骤 | 命令 | 预期 |
|---|---|---|---|
| R1 | 记录改名前设备列表 | `curl -s -H "Authorization: Bearer $TAILSCALE_API_KEY" https://api.tailscale.com/api/v2/tailnet/-/devices \| jq -r '.devices[]\|[.name,.id,.connected,.lastSeen]\|@tsv' > /tmp/ts-before.txt` | 留档 |
| R2 | 重启 devbox 容器 | `docker restart <实例>` | 日志出现 `机器名 devbox-<宿主>-<6位>` |
| R3 | 新名字唯一 | 对比 `ts-before.txt` 与 R2 后列表 | tailnet 上只有一个目标名设备；旧 `devbox`/`devbox-2` 已按四条规则清理（离线>24h） |
| R4 | 清理日志留痕 | `docker logs <实例>-ts-cleanup 2>&1 \| grep 删除孤儿设备` | 每条删除含设备名/id/lastSeen/规则 |
| R5 | 名字持久化 | `docker exec <实例> cat /var/lib/devbox/tailscale-hostname` | 与 R2 名字一致；再次 restart 不变 |
| R6 | 备份携带 | 执行 backup-values.sh 后看备份 `<sharecode>.yaml` 的 `devbox.tailscale.hostname` | 与 R5 一致；index.yaml 含 ts_hostname 列 |

## 2. LAN / TS 入口矩阵（M2/M3 列）

| # | 命令 | 预期 |
|---|---|---|
| R7 | `WB_LAN_IP=<IP> bats solutions/devbox/tests/entry-matrix.bats --filter M2`（容器内挂载执行或本地 bats 指向 BASE） | M2-auth/home/term/dsh/magpie 全绿 |
| R8 | `WB_TS_IP=<100.x> bats ... --filter M3` | M3-auth/home/term/dsh/magpie 全绿 |

## 3. 门户侧（M4 分享码 / 监控 / VPN 订阅）

| # | 命令 | 预期 |
|---|---|---|
| R9 | `python3 develop/devbox/workbuddy/tests/browser-e2e.py`（需门户域名+sharecode env，见脚本头部） | 8 页面 + 专项全绿 |
| R10 | `RUN_SKIP_CASES=1 bats solutions/devbox/tests/ts-lan.bats` | TL1~TL7 全绿（TL6/TL7 真机连通） |

## 4. 启动耗时基线（T7）

| # | 命令 | 预期 |
|---|---|---|
| R11 | 重建容器并计时到 `/login` 可用 + SERVICES.md 生成 | ≤ CI 阈值（IMAGE_MAX_MB 同级 repo Variables：`STARTUP_MAX_SEC`，默认 180s；CI smoke job 自动记录） |
| R12 | **发版必勾**（v12 §6）：Magpie 面板升级插件 E2E（v11 U3）——优先跑 `MG6`（容器内 `npm i -g playwright && npx playwright install chromium` 后，设 `MAGPIE_E2E_URL`/`MAGPIE_E2E_KEY` 执行 `bats tests/magpie.bats --filter MG6`）；无 Playwright 环境则人工面板点更新 → `magpie.bats` MG2/MG3/MG4 复查（落盘/无硬链/网关 /v1/models），**附升级前后截图** | 更新成功、版本=清单、重载可加载；失败按 troubleshooting.md 四步归因并附 dsh-plugin-doctor.sh 输出 |
| R13 | DSH 面板安装插件 E2E（v11 U3/§4）：面板装插件 → `dsh.bats` DS2/DS3/DS5 复查 + `dsh-plugin-doctor.sh` 全量输出归档 | 安装成功、权限类错误消除（EACCES 归零）、失败分层归因（网络/包不存在/兼容/权限/锁） |
| R14 | 源策略探测（v12）：重启容器 → SERVICES.md「依赖源策略」段与启动日志核对生效源/**逐端点连通性与延迟**；显式 `NPM_REGISTRY`/`SOURCE_POLICY` 覆盖各验证一次；若 `GH_PROXY` 仍在 env 中，确认出现弃用告警 | 策略符合 v12 GitHub 优先矩阵（GH 不通 → mirror*）；覆盖生效（mode=manual-*） |

## 5. 验收结论模板

```
- run-ts-tests.sh --offline：全绿（粘贴输出）
- R1~R14：逐条 [x]/[ ]
- 改名前后 tailnet 设备对比：/tmp/ts-before.txt vs 事后列表
- 未执行项与原因：
```
