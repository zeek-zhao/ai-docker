# CH-001 变更记录
> v23 整理注记（2026-12-15）：本件自顶层 docs/ 迁入 docs/方案/（原名保留，git mv 保历史）。

> **v22 上收注记（2026-12-15）**：本文件自 solutions/devbox-ssh/docs/04-变更记录.md 整体上收至顶层 docs/（方案目录内 docs/ 依 docs/规范/22-解决方案命名与布局规范 取消）。内容未改写。

> 文档编号：CH-001 · 版本：v2.3 · 日期：2026-11-28 · 作者：zeek.zhao（AI 维护） · 评审：— · 状态：滚动更新

| 日期 | 版本 | 分支 | 变更内容 | 执行人 |
|------|------|------|----------|--------|
| 2026-11-27 | v1.0 | main | AGENTS.md 仓库工作流规范基线提交并推送；设为默认分支 | AI（zeek.zhao） |
| 2026-11-27 | v1.0 | ai-devbox | 创建开发分支（基于 main）；文档先行：TD-001/PL-001/TR-001/RK-001/CH-001 + README 落档 | AI（zeek.zhao） |
| 2026-11-27 | v1.1 | ai-devbox | M2 提交 4287572：Dockerfile 五阶段 + compose + build/run 脚本 + gitconfig | AI（zeek.zhao） |
| 2026-11-27 | v1.2 | ai-devbox | M3 提交 07c7aff：entrypoint 六步启动 + auth-gate + Caddyfile + zsh/homepage 配置 | AI（zeek.zhao） |
| 2026-11-27 | v1.3 | ai-devbox | M4 提交 f1365c7：age 五脚本 + manifest + SK-001 + .gitignore；Dockerfile/compose 挂点 | AI（zeek.zhao） |
| 2026-11-27 | v1.4 | ai-devbox | D4 变更（M5 构建排障）：企业网 TLS 重签导致容器内 HTTPS 全挂；新增私有 CA 注入机制（build.sh 注入 .buildctx/ca → base 阶段 update-ca-certificates；apt bootstrap 先 http 后切 https），R10 登记 | AI（zeek.zhao） |
| 2026-11-28 | v1.5 | ai-devbox | M5 冒烟排障与修复 4 缺陷：①Caddyfile 放行 /login /logout（原被 forward_auth 拦截成重定向死循环）②兜底 handle 移至 route 末位（原吞掉 /term 等子路由）③HomePage 启动加 HOSTNAME=0.0.0.0（Next standalone 原绑容器 IP 致 502）④首页反代 header_up 改写 Host（Next.js 16 Host 白名单校验致 400）；D5 变更：homepage 各版本 release 均无二进制资产，改 FROM ghcr.io/gethomepage/homepage 提取；auth-gate 漏拷补 COPY；字体下载改 sh 兼容写法；冒烟结论：鉴权闭环/四路由/工具链/SSH/dry-run 全绿 | AI（zeek.zhao） |

| 2026-11-28 | v1.6 | ai-devbox | R11 事故处置：M1 文档密钥类占位符被填充真值入库，PUSH PROTECTION 拦截（GH013）；清除+filter-branch 重写 7 笔提交+gc，全历史 0 命中后成功推送；交付收尾：Issue #1（标注 ai-devbox）、PR #2、本地 merge --no-ff 0a39509 推 main（合并提交身份合规）；RK-001 v1.3、TR-001 v1.3 收尾 | AI（zeek.zhao） |

| 2026-11-28 | v1.7 | ai-devbox | M6 启动（TD-002/PL-002）：CI workflow 建设（双分支触发/日期 tag Asia/Shanghai/latest/GHA 缓存/CA 兜底等效）；三项决策确认（触发范围/可见性实测兜底/时区） | AI（zeek.zhao） |

| 2026-11-28 | v1.9 | ai-devbox | M7 DSH+Magpie 集成（TD-003/PL-003）：DSH 0.2.2-rc.5+magpie-cli v0.1.4984 内置；D12 fence trusted-host、D15 删 copy_headers Cookie、D16 @magpie_api Referer 分流；CI 8 轮（含 1 失败）；全链验收 API 9/9+浏览器 4 截图全绿；TR-001 v1.6/RK-001 v1.5(R13) 同步 | AI（zeek.zhao） |

| 2026-11-28 | v2.5 | 2026-11-28 | M12 收尾：CI 两轮（ARG 位置/R19 时序）；Tailscale 实连验收（首启解密登录+免登录重启+hostname 固定） |
| v2.4 | 2026-11-28 | M12：D29 Tailscale 密文+state 卷免登录；DSH_NPM_SPEC ARG；DevBox 更名；docs 重组 |
| v2.0 | ai-devbox | M8 开发环境补全（TD-004/PL-004）：任务① /v1 直通+MAGPIE_TRUST_PROXY=1、任务② ys 主题替代 p10k、任务③ NODE_EXTRA_CA_CERTS 修复 DSH 出网、任务④ tmuxs 工作台（默认 5 窗×4 格）、任务⑤ vim-fast+ys/11 插件/lf/yq/hadolint/repo；CI 8 轮（6 失败修复）；终版验收 15/15+田字格+浏览器快照全绿；TR-001 v1.7/RK-001 v1.6(R14) 同步 |

| 2026-11-28 | v2.1 | ai-devbox | M9 排障（TD-005）：Magpie 同端口 Bug 核查（当前部署已分离，不成立）；dsh 403/插件无法获取根因=fence Origin 白名单（D17 header_up Origin 修复）；CI 104d454；验收 API 矩阵+浏览器 Plugins 全载；RK-001 v1.7(R15)/TR-001 v1.8 同步 |

| 2026-11-28 | v2.2 | ai-devbox | M10 DSH 插件迁移 web 版（D26）与 Magpie 插件安装排障（D18）：构建期插件安装修复（pnpm v12 --allow-build）、web profile 首启播种、entrypoint token 轮询兜底、magpie 写类 API fence 同源化；终版验收插件面板 27 开关全启+写 API 200/204；TR-001 v1.9/RK-001 v1.8(R16) 同步 |

| 2026-11-28 | v2.3 | ai-devbox | M11 web profile 插件更新修复（bundles 同步剔除+maxTokensField 枚举修正）、Magpie→DSH 供给链路打通（llm-pi-ai patch 激活+MAGPIE_GATEWAY_KEY 导出）、版本自动匹配工具 plugin-version-match.sh（D28）、pnpm store 固化决策（D27 不 purge）；TR-001 v2.0/RK-001 v1.9(R17) 同步 |

> 后续每个里程碑合并/交付均在本表登记新版本行。
| 2026-11-28 | v1.8 | ai-devbox | M6 收尾：CI 镜像 7 轮自迭代闭环（tag 0036→0120）：D8 filebrowser hash+users import 数组注入（弱密码双重拒绝）、D9 scope="."（路径双重叠加 404）、D10 services.yaml 键名式（homepage v2.8）；终版验收 22/22 + 浏览器三服务截图全绿；TR-001 v1.5 / RK-001 v1.4(R12) 同步 | AI（zeek.zhao） |

## 2026-12-02 · 归位 + Dockerfile 合一 + 废弃 age 加密

- **Dockerfile 合一**：`solutions/devbox/Dockerfile` 成为唯一镜像定义；`final` 阶段叠加 VPN（Xray + render-config + entrypoint-vpn + 内置 config），新增 `deploy` 阶段（FROM 已发布基座 + 同组叠加）供快速部署。
- **配置渲染体系**：`config/{values.default.yaml,manifest.yaml,vpn/,devbox/}` + `scripts/render-config`（Go，v2.0.0）；启动时渲染 Xray/Caddy/gitconfig/tokens/SSH/tailscale，未挂载时用内置默认值，VPN 开箱可用。
- **废弃 age 加密**：删除 `secrets/`（*.age/key.pub/manifest.json）、`scripts/{age-keygen,decrypt,encrypt,restore}.sh`、`docs/guides/backup-secrets.md`；`entrypoint.sh` 去还原段；Tailscale authkey/apiKey 改读渲染产物；compose 去 key.txt 挂载；`install.sh` 去 key 交互；CI 镜像层加密（FR-B4）一并废弃。
- **修复**：`ts-cleanup.sh` 含 2 个 SOH 控制字符（导致 `command not found`）；一次性调用不再 `exec sleep` 常驻。
- 凭证异地备份：私有仓 `zeek-zhao/backup` 的 `devbox-workbuddy/`（`deploy/workbuddy/scripts/backup-values.sh`）。


## v2.6（2026-11-28）
- TD-009/T13 全量落地：随机密码+弱密码警告（D30）、SERVICES.md 服务汇总（T13.4）、10 件增强软件+lazygit/dust（T13.5）、tmux 鼠标默认开（D33）、upgrade.sh 四通道运行期升级（D34）、SSH 三算法密钥+GH token age 备份至 zeek-zhao/backup@devbox-secrets（T13.8）、GD-004/GD-005/BK-001 文档、15 份 TD/PL 归位 docs/plans/、zeek-ai-devbox→devbox 全局改名、AGENTS 仓库根规范适配（M13）。
- CI 修复链：silversearcher-ag 包名（fc09b0c）、dust 目录名 v 前缀（cd791aa）、R20 filebrowser 限流回退（1143301）、R21 Tailscale 阻塞+fd/bat 链接+upgrade 探测（895b9d1）。
- 交付：镜像 07a35d52（devbox:latest）；验收 10/10 软件+mouse+汇总四段+Tailscale online hostname=devbox+六服务 10 端口。

## v2.7（2026-11-29）
- D37：修复用户环境 compose 启动 restart 循环（默认 uid/gid=1000 撞基础镜像内置 ubuntu 账号，建账号前清理）；compose image 参数化 DEVBOX_IMAGE；R22 登记（e5649e9）。

## v2.8（2026-11-29）
- M15 八项（TD-010/PL-010）：①登录页 fmt 错位根治（%d 对齐，EXTRA 消除）②DSH 对外地址四级解析链（PUBLIC_URL 优先）③tmuxs 参数化+kill 子命令 ④tmux OSC52 剪贴板（set-clipboard on）⑤随机密码默认化（compose 默认空）⑥.env 集中配置（.env.example 模板入库）⑦magpie 去 --gateway 面板化（Agents/Sessions/Library 可见；官方无 Docker 镜像实测）⑧D38 全组件版本 auto 最新（构建时探测+GHA token 绕限流+稳定版回退）。

## v2.9（2026-11-29）
- M16：代码清理（run.sh/compose build 段/过时 README/SERVICES.md 字面变量）；GD-001 v1.1（.env 流程/凭证查询/Tailscale 五步/§7 Bats）+README v1.2+索引 19-22；Tailscale 首启自动登录落地验证（R24 挂载点对齐）；Bats 冒烟测试 BTS-001 21 用例全 PASS，拦截 R25（root 兜底残留）与部署弱密码残留（0d6cab4+1b7343b）。

## v3.0（2026-11-29）
- M17「启动即用」六项（TD-012）：①ts-cleanup init 防重名（TAILSCALE_API_KEY .env）②BASE_IMAGE 固定 digest ③key.txt 备份 backup/devbox-keys（private 红线）④tmuxs 四预设 dev/ops/ai/write+临时 N 窗+已存在补窗 ⑤magpie-restore（openssl 口令解密+dev 重启）⑥dshmarket-restore（gist profile 备份展开）。GD-001 v1.3（§6.1-6.3）。提交 99c88a9→ea32317→6c6aa54。

## v3.1（2026-11-29）
- M18：TAILSCALE_API_KEY 密文化入库（secrets/tailscale-api-key.age，ts-cleanup 免 .env 配置=凭证优先级 env>内置密文）；tools/magpie-backup.sh 备份闭环（对称 magpie-restore）；tools/env-check.sh .env 校验器（--ports 解析修正）；tmuxs 无 tty attach 保护+临时模式补窗；Bats 扩至 25 用例（B5 节）全 PASS；GD-004 v1.2 §5.0。

## v3.2（2026-11-29）
- M19：镜像瘦身（web-profile 双份 node_modules 单份化 ~-627MB；entrypoint 播种改 desktop 硬链接）+交付态 apt update（容器内装包免 update）；Bats 扩至 31 用例（B6：apt 干跑/ts 100.x/filebrowser 登录/upgrade --check/magpie-backup 真实上传/healthy）；GD-006 security-ops.md 密钥总表（作用/加密/提交边界/更新时机+部署/轮换/灾备流程）；README v1.3 最小使用路径；workflow trivy 扫描+GHCR 保留 10；compose healthcheck+ts-cleanup 常驻周期化+Magpie 每日备份（ENABLE_MAGPIE_BACKUP）。

## v3.3（2026-11-29）
- M19 终态：CI 三线全绿（build/scan/cleanup，修 delete-packages 无效 permission、RUN 续行符吞行、join int 列表）；瘦身 latest 4.53→3.96GB（skel-dsh-web 单份化+硬链接播种）；交付态 apt update（B6.1）；healthcheck healthy（B6.6）；Bats 扩至 **31/31 PASS**（拦截 R26 .env 行内注释并值坑，env-check 已加防御）。
| v3.5 | 2026-11-29 | M21：CI Bats 门禁 smoke-test job+weekly 维护（digest 跟进/deps-drift 巡检）；Bats 条件化与悬挂根治（kill-server，本地 3s 31/0）；M20 weekly job 缺项补落与纠偏；CI f481eac 五 job 全绿 |

## v3.6（2026-11-29）M22 脱离仓库独立交付（TD-016）

| 变更 | 说明 |
|---|---|
| 镜像内置部署模板 | final COPY docker-compose.yml → /opt/devbox/compose.yaml（install.sh 从镜像导出，彻底脱离仓库） |
| install.sh 单脚本安装 | 仓库根 + 镜像 /usr/local/bin 双载体；UID/GID 自动、端口占用自动 +1 避让、密码留空=随机；--uninstall 防盲卸载 |
| ENABLE_TLS 默认 1 | entrypoint 预生成自签证书对（CN=devbox；tls internal 对 IP 无域名站点握手失败实证）→ https 自签；healthcheck/探活/Bats 全量适配 |
| tmux 拖选即复制 | set-clipboard external + MouseDragEnd copy-selection-and-cancel + display 反馈；secure context 下 OSC52 直进浏览器剪贴板 |
| 缺 key 醒目提醒 | 启动检测三路径无 key → ⚠ + 受影响功能清单四项 + 交互倒计时 10s / SKIP_KEY_CONFIRM=1，不中断启动 |
| 同名防呆/插值化 | container_name= ${DEVBOX_NAME:-devbox}；install.sh 启动前检测同名容器拒绝（多实例接管事故闭环）；uninstall 拒绝无 compose.yaml 目录盲删 |
| ts-cleanup 无 key 常驻 | exit 0 → exec sleep（unless-stopped 下避免 Restarting 循环刷日志） |
| Release devbox-1.0.0 | GitHub Release 附 install.sh 交付 |

| v3.7 | 2026-11-29 | M24 install 交互终版：同名问名/摘要确认/空占位热启用/--enable-key/完成段测试指引+entrypoint -s 判定+镜像内置冒烟（R28-R30） |

| v3.8 | 2026-11-30 | M26 | .env 交互式配置落地（ask_var 12 问/密码不回显/摘要确认+e 重改/--env-key 跳问/.env 0600+17 键）；清理：reports 旧截图、plans 28 号重排（TD-018）；R32=误删 docker-compose.yml（Dockerfile:399 模板构建源）；R33=CI install 门禁收敛非交互子集（runner script pty Broken pipe）；B4.3 兑换用例改 127.0.0.1 直达（hairpin 不可依赖）；install.bats 终版 6 用例（pty 用例 LOCAL-ONLY） |

| v3.9 | 2026-11-30 | M27 | 214 侧 DSH 模型 404 排障：双跳 SSH（jenkins@214→容器 2222）只读取证（网关 200/patch 合规/监听全绿排除服务侧）→ Caddy access log 实捕 404 全部 X-Powered-By Next.js=落 homepage → 根因=插件 XHR 绝对路径无 /dsh 前缀 → D41 @dsh_xhr 分流（Referer=/dsh→3081）；214 容器热修（optimizer 409 业务应答）+工程源码落地；附带发现 bili 插件 billion-context.json 空壳（providers:{}）仅告警不阻塞对话、skills-manager disabled:true 为快照自带状态；215 重启密码轮换提醒（DEV_PASSWORD 未固定） |

| v4.0 | 2026-11-30 | M28 | install.sh 强制交互终版（TD-018 §6）：删除 --yes/SKIP_CONFIRM 自动默认路径（显式拒绝）；无 TTY/读 /dev/tty 失败（has_tty 实开测试，dash 特殊内建重定向静默退出坑：必须 true+花括号）明确报错退出零变更；age 私钥 key.txt 完整路径必答（skip 允许，不搜不猜）；新增 ENABLE_TLS 问答；完成段显示登录密码+DSH/Magpie/HTTPS 链接；Dockerfile 加 playwright chromium-headless-shell 系统依赖；DSH 集成 dsh-web-notification（profile-package.json）；install.bats 契约重写（B7.4/B7.5/B8.4/B8.6 非交互 4/4 绿；pty 子集 LOCAL-ONLY）；CI 门禁 filter 同步 |

| v4.1 | 2026-12-01 | M29 | DSH 远程访问自适应绑定+固定密码：entrypoint 多来源信任收集（DSH_PUBLIC_URL/PUBLIC_URL host、容器全部 IPv4、tailscale0 100.x、DEVBOX_EXTRA_TRUSTED_HOSTS 用户额外项）逐个列举禁通配符，写 trusted-hosts.txt 并逐个 --trusted-host 传 dsh web；代理环境仅提示不加信任；密码固定化：安装器随机生成 24 位写入 .env（来源标注 自设/随机生成），重启不变；完成段输出「绑定信任来源 N 个」汇总；smoke B4.2b（trusted-hosts.txt 存在且无通配符/0.0.0.0），31→32 项 |

| v4.2 | 2026-12-01 | M30 | 历史债集中清理（TD-019）：upgrade.sh dsh 升级重启对齐 M29 多来源 --trusted-host（原仅 DSH_PUBLIC_URL 单项）；smoke 新增 B4.2c（dsh 进程参数逐个 --trusted-host 与清单数量一致），32→33 项；B8.3 pty 自动化尝试失败维持 LOCAL-ONLY（python pty 启发式与 script 同类不稳定）；关闭已交付里程碑 issues #5/#11/#23/#26 | AI（zeek.zhao） |

| v4.3 | 2026-12-01 | M31 | 浏览器 E2E 全功能验收（TD-020）：agent-browser+Chrome 真实浏览器过 E1 认证门/E2 Homepage/E3 DSH token 登录/E4 Magpie 全导航/E5 双 Host 信任链（清单与进程参数一致）/E6 SSH tmuxs/E8 SERVICES.md 全绿；发现并修复 D1=upgrade.sh 重启写 /tmp 日志被 fs.protected_regular 拒绝致 magpie 未拉起（rm -f 先清旧文件）；教训=本地 latest 镜像陈旧须先校验 digest | AI（zeek.zhao） |

| v4.4 | 2026-12-01 | M32 | 文档体系 ISO 化（需求方全案确认）：新增 DC-001 文档控制程序（编号规则/受控头/版本状态/可追溯）、FM-001 功能全景矩阵（功能↔里程碑↔配置↔测试↔文档五向追溯 25 行）、DV-001 开发指南、TS-001 测试指南（Bats+E2E 固化）；docs/README 升级为受控总索引 DC-002（全清单+三阅读路径）；里程碑表收口至 M32；历史任务书归档不回溯 | AI（zeek.zhao） |

| v4.5 | 2026-12-01 | M33 | ①通知调研：确认 dsh-web-notification 即为目标功能（Web Notification 页面开着即弹），不加 ntfy 兜底，权限排查指引入 troubleshooting；②T2：entrypoint 新增 Tailscale 探测步骤（status --json 取 IP+MagicDNS 写 /run/devbox/dsh/ts-hosts，未登录不阻塞），DSH 信任收集读该文件并回落 100.x；③O4：install.sh age 密钥格式预校验（AGE-SECRET-KEY- 头）+600 权限兜底；④O5：新增 tools/check-docs-trace.sh（.env.example↔compose↔tools、FM-001↔tests 一致性），修正 6 处键漂移并补 .env.example TLS/DSH 段；⑤O6：dsh-market gist 定时备份（ENABLE_MARKET_BACKUP，日志落 /run/devbox/backup-logs）；⑥O2：tests/e2e.mjs（Playwright E1/E3/E4）+ CI e2e-browser job + E5 信任链一致性断言 | AI（zeek.zhao） |

| v4.6 | 2026-12-02 | M34 | Tailscale 启动与 DSH 信任链优化（TD-021，六项）：①T2 探测写 .done 标记，DSH 信任收集等待落盘（非空或 done，≤30s），消除首启 MagicDNS 缺席竞态；②探测结果持久化 /var/lib/devbox/ts-hosts.cache，空时回落缓存；③age 解密提炼 ts_resolve_authkey()（两链复用）；④JSON 提取改 jq 独立脚本 tools/ts-extract-hosts.sh（随 tools/*.sh 进 /usr/local/bin，可被 Bats 独立测试）；⑤出口节点广播改 ENABLE_TS_EXIT_NODE 开关（默认 0，多实例免多余 approve）；⑥探测/缓存回落日志可见；smoke 33→35 项（B4.2d 解析样例/B4.2e 无重复） | AI（zeek.zhao） |

| v4.8 | 2026-12-02 | M35 | 统一凭据输出与代理/更新开关（TD-022，T1-T3+O1-O5）：①tools/gen-services-md.sh 统一生成 SERVICES.md（Magpie ?k=/DSH token 即用链接、入口+MagicDNS 双列、key 缺失警示、可重跑刷新）；启动日志与 install.sh 完成提示均打印该文件全文；②MAGPIE_WEB_KEY 默认随机并持久化 /var/lib/devbox/magpie-web-key（O2）；③DSH_PUBLIC_URL/MAGPIE_WEB_URL 回落链补 ts-hosts（O3）；④docs/guides/caddy-proxy.md（T2 入口/出口/访问方式，O4 TLS 终结点=同端口自签）+tailscale-access 端口勘误；⑤CI AUTO_UPDATE_DEPS 开关（workflow_dispatch input 可覆盖；0=固定当前镜像版本仅重建，探测失败跳过构建）（T3）；⑥check-docs-trace WARN 正则修复（O1）；⑦smoke B9.1-B9.4，35→39 项，CI 门禁同步；⑧D35：O2 随机 key 生成的 tr|head 管道在 pipefail+set -e 下 SIGPIPE(141) 杀掉启动脚本（CI 实证），改子 shell || true 防护并给 gen/cat 输出兜底 | AI（zeek.zhao） |
| v4.8.1 | 2026-12-02 | M35 | D36/D37 缺陷修复：①D37 根因——entrypoint.sh 的 DEV_PASSWORD/ROOT_PASSWORD/DEV_PW_GENERATED 从未 export，M35 改 gen-services-md.sh 子进程生成 SERVICES.md 后凭据渲染为「（未注入）」（B2.3/B2.4/B3.1 CI 必红），修复=启动脚本导出三变量；②D36——B9.1 的 `<宿主IP>` 断言在无 PUBLIC_URL 环境（CI）必然失败，改为校验无 env 名/url.txt 残留；③B2.3/B2.4/B3.1 增加重试（各 5 次×2s）抗启动竞态；④教训：本地验证必须确认镜像 digest 与被测 commit 一致（本次本地 8c9a67f=M33 旧代码造成的「全绿」假象） | AI（zeek.zhao） |
| v4.8.2 | 2026-12-02 | M35 | D38 缺陷修复：gen-services-md.sh（子进程）拿不到 MAGPIE_WEB_KEY（D37 同类遗漏），SERVICES.md 的 /magpie/?k= 链接嵌了回落值 devbox-magpie-key，与面板实际随机 key 不符 → E4 兑换失败 0/10 导航词（CI 实证）；修复=gen 调用 env 前缀补 MAGPIE_WEB_KEY；CI e2e 的 MAGPIE_KEY 同步改为从 SERVICES.md ?k= 解析（6595b37）；教训：凡子进程消费的凭据变量必须显式透传 | AI（zeek.zhao） |

> M33 收口（2026-12-01 22:05）：CI `e2e-browser` 门禁全绿（E1/E3/E4 + E5 信任链 file=1/args=1）。落地过程 14 次修复要点：npm 走 npmmirror（4s，原默认源 12min 超时）；浏览器最终改 Google Chrome 官方 deb（playwright CDN 容器内 18min 超时、chromium-browser 为 snap 过渡包不可用）；ESM 脚本拷 /tmp/e2e 解析、密码取 SERVICES.md、heredoc 落盘避免嵌套引号；E4 Magpie 用默认 key `devbox-magpie-key` 兑换，导航命中≥3 断言；CI pull digest 10 次重试修复 GHCR manifest 同步竞态。
| v4.9 | 2026-12-05 | v8 迭代（凭证分场景/真机收敛，R1~R6/H/I 系列）：R1 凭证分场景生成（workbuddy 自动持久化 / local 询问或随机 / STRICT_SECRETS 报错）；R3 vpn.bats（VP1~VP4）入 run-tests；R4 HomePage 每服务三链接（分享码/TS 100.x/局域网）+凭据按服务独立注入；R5 DSH 默认信任五类来源、过滤通配符与 0.0.0.0；R6 凭证库日志改走 stderr 防 UUID 混入；portal.service 可移植安装；local 部署外壳补齐（compose/env/start/stop）；Trivy 拆门禁/报告仅 CRITICAL 阻断并登记历史遗留豁免；OCI revision label 追溯；发布封装脚本 | AI（zeek.zhao） |
| v4.10 | 2026-12-06 | v9 迭代（真机验收，M/O/P 系列）：挂载双链路收敛+挂载点属主对齐+TLS 口径统一；filebrowser 单实例聚合根（data/workspace 可写、workbuddy 只读，聚合视图改 bind mount）；三入口鉴权对齐（sharecode 换票兜底+开关生效）；TL6/TL7 真机连通用例+mounts.bats 挂载断言；file-share 文档落地化；门户浏览器登录 CSRF 配对修复；homepage 进程守护循环；实机验证修复（sharecode 注入链路/start-devbox ROOT）；_fb_bind $3 set -u 与 docker run 续行注释截断两处修复 | AI（zeek.zhao） |
| v5.0 | 2026-12-06 | v10 合并整改（六板块，提交级追溯见 git log v10 系列）：①目录规整 D1~D11——安装器三件套归位 solutions/devbox/install/、根 tests 删除并取消例外条款、workflow 改名 devbox-build.yml、tools 分层 runtime/build/ops、生成物出库构建期动态生成、docs/archive 归档上移、wb 侧重叠文档收敛指针、根 README 重写仓库地图；②版本升级 V1~V6——Magpie 二进制构建期解析 latest（回退 0.1.5473 告警）、插件清单构建期动态生成、DSH_NPM_SPEC 清理、upgrade.sh 非持久口径+镜像版本对照；③镜像管理 IMG1~IMG6——weekly-maintenance 补 schedule 修 checkout、cleanup-ghcr 分页/排序/审计、XRAY 锁 digest、部署 digest 打印、体积门禁、provenance+SBOM；④TS 机器名唯一化 §7——cred 库 hostname 类型（devbox-<宿主≤20>-<6位随机>）、四条孤儿判定、ts-cleanup v2、compose 一次性 init 时序修复、三层隔离测试 HN1~8/TC1~10/L3 全绿、tailscale-access.md《TS 机制说明》；⑤测试矩阵 T1~T7——CI E2E 不挂 /、entry-matrix.bats 服务×入口 1v1、MATRIX.md、REAL-HOST.md、portal-acceptance（手动）、启动耗时基线 | AI（zeek.zhao） |
| v5.1 | 2026-12-06 | v11 整改（动态源探测/DSH 权限/全景收口）：A1~A5 启动期源探测（08-source-policy 三端点决策矩阵+落盘+npmrc/bunfig+注入 Magpie/DSH+SERVICES.md 生效源段，构建期 bun/pnpm 显式 registry）；B1~B3 dsh-plugin-doctor.sh 诊断 + 60-dsh 启动守卫（profile 属主回收/残留清理）；C1 Caddyfile flush_interval -1 ×4；C2 magpie 生成器 GH_PROXY_PREFIX + github 不可达跳过告警；C3 CI subscription 双副本一致性断言与官方源硬链断言；C4 chown 早退按需递归；C5 .dockerignore；C6 面板更新插件四步排查；C7 插件兼容口径文档；D magpie.bats/dsh.bats（MG1~5/DS1~6，真实容器实测 11/11，E2E 显式 SKIP） | AI（zeek.zhao） |
| v6.0 | 2026-12-06 | v12 收口（源策略对齐口径+运行期代理前缀+风险拆解）：①决策矩阵 GitHub 优先——GH 不可达直接 mirror（废除 official-gh-proxy 防国内"能连但慢"误判），探测加延迟阈值（PROBE_MAX_SECONDS 默认 1.5s）、端点补 github.com/codeload.github.com 三域聚合、五端点并行（总耗时≈单端点超时）；②github: 依赖构建期固化为前缀+tarball URL，运行期不可原地更新边界写入 maintenance.md 并由 SERVICES.md 自动标注；③GH_PROXY 拆名——运行期代理只读标准 HTTP(S)_PROXY，旧 GH_PROXY 弃用告警，compose 注释两语义分列；④档案播种 cp -al → cp -a --reflink=auto（web/desktop 互不影响结构保证）；⑤~/.npmrc/bunfig 幂等 upsert 保留用户 scope/token 行；source-policy.env 增 644 只读副本（剔除代理键）；⑥policy.bats（P1~P11 假探测四象限/阈值/三域聚合/显式覆盖/upsert/弃用告警）+ MG6 Playwright 面板升级半自动（env 缺失 SKIP，REAL-HOST R12 发版必勾）+ doctor 无 sudo 降级属主推断；⑦.dockerignore 死规则清理 + 根目录最小 .dockerignore；CI 纳入 policy.bats | AI（zeek.zhao） |
| v6.1 | 2026-12-06 | v13 排查整改（DSH/首页不可用根因 + 健壮性加固）：①播种加固——体积预检 1.2×：空间足走 CoW/不足回落硬链接（零空间），critical 水位（<512MB）强制硬链接；坏档案（web/desktop 嵌套/残留）自动重建；失败显式化（rm -rf 重试一次 + seed-failed 标记 + ERROR 日志，杜绝静默降级）；耗时打点；路径可注入便于测试；②首页日志可追溯——取消 `: >` 清空改追加，>2MB 轮转保留 3 份，崩溃循环写 `[时间戳] homepage exited rc=N`；③DSH 二进制定位——nvm which node 精确路径替代 ls\|head -1，候选全打日志，enabled 标记仅在确认 3081 可连后写（重试 3 次）；④存活探测 + 水位——90-smoke 端口 3000/3081/3430 探测写 SERVICES.md/日志，start_base 末尾 df 水位检查（<2GB 告警/<512MB critical），Caddyfile 四反代块加 lb_try_duration 2s（上游未起返回 503 非 502）；⑤v13.bats（V13-1~8 注入测试，容器实测 8/8）+ CI 纳入；全量 bash -n / shellcheck / Caddy adapt 过 | AI（zeek.zhao） |
| 2026-12-09 | v6.2 | refactor/img-layer-001 | IMG-LAYER-001 v1.1 收口（M36）：①solutions/devbox/layered/ 三层资产（Dockerfile.base/config/dsh + build-layer/hash/pull-layer/resolve-dsh/verify/rollback 脚本 + layers.yaml/registry.yaml 内容寻址）；②workflow 分层接入（Secrets 供 CA、outputs.digest、scan/smoke/e2e 对 dispatch 放行）；③CI 收敛 5 缺陷（D1 resolve state 目录 / D2 update-base-image 路径 / D3 base merge 漏 vim-fast 成品+go 软链 / D4 Dockerfile.dsh ARG 作用域 / D5 verify --entrypoint 可选参吞镜像名+dsh 层 ENTRYPOINT 挂死，verify 重写为逐项断言+timeout）；④run7/8 全链路绿（build+scan-gate+smoke+e2e），dsh digest sha256:4adaf13427e1…（dsh-v0.2.2-rc.5）；⑤M6 部署切换 deploy-state digest+本地复验（healthy/dsh CLI/portal 302）；R36/R37 登记 | AI（zeek.zhao） |
| 2026-12-09 | v6.3 | fix/e2e-b11-r38c | R38C 收口（issue：20261209-skel-settings种子链与e2e-B11闭环-R38C.md，提交 e894404）：①60-dsh R38 补种改显式逐文件+迁移后置幂等；②e2e B11 接受 settings.yaml.imported（web 启动导入属正常消费）；③MATRIX.md TS 入口 IP 实测更新 100.96.211.21。验证：e2e 26/26×2 轮全绿、bats 131/131 全绿；CI 48233122777/48236801809 success、R37 dispatch 204。运营：宿主镜像清理 310→11 回收 ~185GB，容器全 healthy | AI（zeek.zhao） |
| 2026-12-09 | v6.5 | main eea9841 | 九项整改+crash-loop 根因（issue：20261209-v65九项整改与crash-loop根因-magpie统一身份.md）：①根因=60-dsh ts-hosts 回退赋值 grep 空结果+pipefail 返回 1 致 set -e 退出（xtrace 实证），两处 && 链改显式 if、05-vpn UUID 提取 || true、entrypoint.sh ERR trap 定位；②magpie user=1000 统一身份+入口目录挂载（单文件 bind inode 陈旧致 v6.4 恢复逻辑从未生效）；③8 单文件挂载收敛 2 目录+media 目录挂载；④redeploy-clean/backup-lib/backup-deploy-values/gen-mounts-doc 四工具；⑤mirrors.lock 增 devbox_self digest 台账。验证：healthy restarts=0、magpie uid1000、settings 600、三入口链路 200/302/401 全部符合设计 | AI（zeek.zhao） |
| 2026-12-15 | — | feat/v23-docs-tree | v23 整理：自顶层 docs/ 迁入 docs/方案/（原名保留，git mv 保历史），文首加迁移注记；引用面收尾：02-现实差异 文首原方案内 docs/03-风险登记.md 历史名还原 | AI（zeek.zhao） |
