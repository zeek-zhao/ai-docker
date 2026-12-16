# 最终验证报告 —— T-D4 真机完全重置（R1~R8）

> 执行：T-D4 主线代理（td4-reset）；日期 2026-12-16；基线 main=40094f7；
> 方案依据 docs/tasks/方案集与完全重置方案-20261216.md §4；R1 快照 pre-td4-snapshot=a8d2359（lead 执行）。
> 诚实性声明：本报告仅记录已实际执行并验证的事实；未执行/未达成项在「偏差与遗留」如实登记。

## 1 R1~R8 步骤结果表

| 步骤 | 内容 | 结果 | 关键证据 |
|---|---|---|---|
| R1 | 快照备份（lead） | ✅ 完成 | devbox-backup 仓 pre-td4-snapshot=a8d2359；缺口：~/devbox-ssh/config.yaml 权限拒绝未入快照（容器侧已另生成 820B 0600）、ts-status.json 缺失（如实记录） |
| R2 | 服务面拆除 | ✅ 完成 | 五栈 `docker compose -p <项目> down --volumes --remove-orphans`；relaxed_hugle/eloquent_perlman `docker rm -f`；验证 docker ps -a 无 devbox 体系容器 |
| R3 | 数据卷全删 | ✅ 完成 | 删除 devbox-gw_ts-state、magpie-gw_magpie-gw-{ts-state,data,config}；逐个 volume inspect 确认归属；**game-platform_server-data 业务卷未触碰** |
| R4 | 部署目录清理 | ✅ 完成 | ~/devbox-{gw,ssh} ~/mcp-gw ~/magpie-gw /tmp/gw6 等移除，验证目录不存在 |
| R5 | TS 节点处置 | ✅ 完成（logout 语义路径） | TS_AUTHKEY 从现役容器 env 提取沿用；TS_API_KEY 不存在 → API remove 不可用，走 AUTHKEY 复用覆盖语义；快照 ts-status.json 缺失如实记录 |
| R6 | 按拓扑链重部署 | ✅ 完成 | ①devbox-gw → ②devbox-ssh / mcp-gw / magpie-gw → ③devbox-dsh（首次）；五容器 healthy；部署报告 4 栈自动生成（ins_write_report T-D3 首跑）+ mcp-gw 补录 |
| R7 | 一致性验证 | ✅ 完成 | 五方案 §5 清单逐项验证（§3 矩阵）+ svc L1 抽测 + 关键链路探针 |
| R8 | 文档回修与归档 | ✅ 完成 | 拓扑总览 v1.1（<待实勘>5 组收口）；六份报告归档 docs/部署方案集/<ID>/reports/；本报告 + 执行记录 |

## 2 容器终态（2026-12-16 16:59 实勘）

| 容器 | 状态 | 宿主端口 | 容器内 | compose 项目 |
|---|---|---|---|---|
| devbox-gw | Up (healthy) | 8000、2223（发布但死端口¹） | 8000 Caddy / 22 sshd 未起 | devbox-gw |
| devbox-ssh | Up (healthy) | 8001、2222 | 8001 Caddy / 22 sshd / 7681 ttyd / 8081 files / 8082 sysview | devbox-ssh |
| magpie-gw | Up (healthy) | 不发布 | 3425 gateway API / 3430 面板 | magpie-gw |
| magpie-gw-gateway | Up (healthy) | 8443 | 8000 Caddy 网关门 | magpie-gw |
| mcp-gw | Up (healthy) | 8888（HTTPS） | 8888 四站 MCP | mcp-gw |
| devbox-dsh | Up (healthy) | —（netns 共享） | 3081 DSH / 8081 / 8082 / 3000 / 9090 | devbox-dsh |
| devbox-dsh-ts | Up (healthy) | 8010、2224 | TS sidecar（TS serve 443）+ Caddy | devbox-dsh |

¹ devbox-gw 2223 已发布但容器无 sshd 进程，连接拒绝；SSH 统一走 devbox-ssh 2222（偏差 D6）。

卷终态（5 项）：devbox-gw_ts-state、devbox-dsh_tailscale-state、magpie-gw_magpie-gw-{ts-state,data,config}；业务卷 game-platform_server-data 未触碰。

## 3 验证矩阵（五方案 §5 逐项）

| 栈 | 清单项 | 结果 |
|---|---|---|
| devbox-gw | healthy；8000 healthz=200（LAN/TS/短域名三变体）；/selftest=200（LAN_IP Host 实测 5634B 页面）；svc gateway L1=PASS；/proxies/magpie Bearer 门=正键 200 错键 401 | ✅ 全过 |
| devbox-ssh | §5.1 healthy+8001/2222 在列；§5.2 / =200、/file-share/ GET=200、/sys-share/ GET=200、/term/ =200；§5.3 SSH banner OpenSSH_9.6p1 | ✅ 全过（HEAD 探测 404 为上游不支持 HEAD，GET 正常） |
| magpie-gw | healthz=200；面板 ?k= 303 发 cookie；/v1/models Bearer 正键 200 / 错键 401；caller-keys 注册（deploy）；selftest 4 项 3 PASS 1 FAIL² | ✅ 过门槛（1 项 L2 待回修） |
| mcp-gw | healthy；HTTPS 8888 四路由 MCP initialize 全 200（SSE jsonrpc result）；明文 HTTP→400 属 TLS 服务器预期 | ✅ 全过 |
| devbox-dsh | 双容器 healthy；8010 门 TLS + forward_auth 登录 302/首页 200；/v1/models（经门 Bearer）=200；/magpie 门=401；内部 smoke 五项全绿；SSH 2224 banner；TS 节点在线；svc dsh L1=PASS；跨栈 magpie:3425/3430 连通（§6.1 实定） | ✅ 全过 |

² magpie-gw selftest hub/main.tcp[0]@L2 目标 10.22.67.213:3425 失败——3425 按拓扑设计仅栈内网络可达（不发布宿主），自检用例目标配置错误，待回修 services.yaml（偏差 D7）。

自检清单实况（替代「六项绿」<待实勘>⑤）：devbox-gw 1 项 PASS；magpie-gw 4 项（3 PASS 1 FAIL）；devbox-ssh 1 项 PASS；devbox-dsh 1 项 PASS；mcp-gw 无 svc 框架（initialize 探针替代）。

## 4 <待实勘> 回填对照（5 组）

| 组 | 原标记 | 实定结论 | 落点 |
|---|---|---|---|
| ① | §4.1 devbox-gw SSH 随机发布口径 | 2223 发布但死端口（无 sshd）；SSH 走 devbox-ssh 2222；收敛口径待需求方拍板 | 拓扑总览 §4.1/§7.3 |
| ② | §3.2/§6.3 MAGPIE_UPSTREAM 跨栈 + hub 注册 | external network magpie-gw_default 实装（devbox-dsh compose 声明，TS sidecar 挂载）；/v1 200 实测；mcp-gw=四站独立直连，无 hub 注册 | 拓扑总览 §6.1/§6.2/§7.3 |
| ③ | §4.1/§4.3 devbox-dsh 实装端口 | 门 8010 / SSH 2224（8000 锚点、2222/2223 避让） | 拓扑总览 §4.1/§4.3/§7.3 |
| ④ | §5.1 devbox-dsh 预期卷名 | devbox-dsh_tailscale-state 已实装（模板声明未挂载的偏差已补挂载，节点身份持久化验证） | 拓扑总览 §5.1/§7.3 |
| ⑤ | §7.2 mcp-gw 项目名 | compose 项目名=mcp-gw（label 实勘；ai-docker 历史名随 R4 清除） | 拓扑总览 §7.2/§7.3 |

## 5 偏差清单（文档/模板 vs 实际）

| # | 偏差 | 处置 | 后续 |
|---|---|---|---|
| D1 | devbox-dsh 镜像基座为 v20-AC 契约（entrypoint 硬性要求 /run/devbox/deploy-state/devbox-ssh-config.yaml），v26 安装器未渲染 | 手工渲染 ./config/deploy-state/ 并目录挂载（compose 注释标注） | 模板批次接 v26 契约 |
| D2 | dsh 镜像 Caddyfile 模板对 magpie 上游强制 TLS transport（v20 假设），v26 拓扑两上游纯 HTTP → Caddy 加载失败 | 补丁模板挂载 ./config/vpn-Caddyfile（去除 4 处 transport） | 镜像批次更新模板 |
| D3 | dsh 安装器凭据链未接线（.env DEPLOY_ADMIN_PASSWORD/ROOT_PASSWORD 为空占位） | 镜像 ensure_credential 随机生成+持久化（重启沿用验证） | 安装器接问卷凭据链 |
| D4 | dsh compose 模板声明 tailscale-state 卷但未挂载到 sidecar 服务（TS 身份易失） | T-D4 补挂载 + 重建 sidecar（节点身份经卷恢复验证） | 安装器模板回修 |
| D5 | dsh 跨栈连通模板未声明（手动 docker network connect 不持久，重建即失） | compose 声明 external network magpie-gw_default（重建后 /v1 200 验证） | 安装器模板回修 |
| D6 | devbox-gw 2223 SSH 已发布但容器无 sshd（死端口） | 如实记录；SSH 口径=devbox-ssh 2222 | 收敛拍板（不发布/起服务） |
| D7 | magpie-gw selftest hub L2 用例目标误指宿主 3425（按设计不发布） | 如实记录 FAIL | services.yaml 用例改门 8443 或移除 |
| D8 | dsh 8010 门无 /selftest 路由（登录后 404）；手册 §5 相应项待回修 | 以内部 smoke+svc L1 替代验证 | 手册 §5 口径修正 |
| D9 | devbox-gw proxies.yaml mcp-gw 条目 scheme=http 与实际 HTTPS 8888 不符（ENABLE_MCPGW 未启用未受影响） | 如实记录 | 启用前改 https |
| D10 | mcp-gw 部署形态无 ins_write_report 自动链 | 按 tmpl 八节结构补录报告（标注补录性质） | deploy-up.sh 接入报告链（拍板项） |

## 6 遗留

1. TS 节点残留：旧 devbox-dsh 节点（100.85.128.71）离线残留在 tailnet（R6 卷挂载重建后新节点 devbox-dsh-1=100.68.152.24）；无 TS_API_KEY 无法 API 清理——需在 tailnet 管理台手工删除，或后续批次接 API 清理（现役节点功能不受影响）。
2. devbox-ssh 安装报告拉栈 rc=1 / verify rc=1（启动宽限期内健康检查未过，报告如实记录）；后续实勘 healthy 且 §5 全绿（恢复）。
3. devbox-dsh 凭据为镜像兜底随机生成（SERVICES.md 承载），安装器凭据链接线后应改为问卷生成（D3）。
4. mcp-gw 报告补录机制（D10）。

## 7 报告归档清单（docs/部署方案集/<ID>/reports/）

| 文件 | 性质 |
|---|---|
| devbox-gw/reports/部署报告-20261216-140555.md | 安装器自动生成 |
| devbox-ssh/reports/部署报告-20261216-140925.md | 安装器自动生成（首轮，拉栈 rc=1） |
| devbox-ssh/reports/部署报告-20261216-141045.md | 安装器自动生成（重跑终版） |
| magpie-gw/reports/部署报告-20261216-144114.md | 安装器自动生成 |
| devbox-dsh/reports/部署报告-20261216-155131.md | 安装器自动生成 |
| mcp-gw/reports/部署报告-20261216-165900.md | 补录（标注性质） |

脱敏复核：六份报告无 authkey-/ghp_/github_pat_/xox 明文模式；长 hex 仅镜像 sha256 digest（非敏感）；自动报告含 [REDACTED] 标记。

## 8 git

| 提交 | 内容 | SHA |
|---|---|---|
| fix(v26) | <待实勘>5 组实定回填（拓扑总览 v1.1）+ 六份部署报告归档 | 见本文件所在提交（入库后 git log 核对） |
| docs(v26) | 本终版验证报告 + 执行记录条目 | 同上 |

双验证纪律：推送后以本地 git log SHA 与 git ls-remote SHA 核对一致（AGENTS.md §3.5）。

## 9 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-16 | 首版：T-D4 R1~R8 全程结果（八步表/七容器终态/验证矩阵/待实勘回填对照/偏差 D1~D10/遗留/归档清单） |
