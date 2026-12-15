# devbox-ssh 方案总览

> v23 整理注记（2026-12-15）：本件自顶层 docs/ 由 devbox-ssh-01-方案 更名迁入 devbox-ssh-01-方案.md（git mv 保历史）。

> 定位：本件为方案「理想态」（只写理想方案）；现实与方案的出入登记于 docs/方案/devbox-ssh-02-现实差异.md（已由原 05-差距与待办 迁改）。

> 文档编号：DVBOX-SSH-01 · 版本：v1.1 · 日期：2026-12-15 · 作者：zeek.zhao（AI 执行） · 状态：v22 文档结构上收首版

## 1 范围

本文是 `solutions/devbox-ssh/`（SSH 基座镜像方案）的顶层设计文档。v22 文档结构整改（docs/规范/23-方案文档管理规范）取消方案目录内 docs/，原方案内四份设计文档整篇并入本文附录；正文仅保留速览与索引，后续演进在正文修订，附录保留上收时原貌（编号与表述未改写）。

## 2 现行架构速览（2026-12-15）

| 项 | 口径 |
|---|---|
| 镜像形态 | 分层构建（common/layered-image-build）：core→toolchain→base→ssh；`devbox-ssh:ssh-<hash12>` 内容寻址 + ssh 滚动别名；上游摘要钉定 |
| 容器形态 | 单容器多服务（homepage/caddy/ttyd/filebrowser×2/sshd/tailscaled 可选），Caddy 统一反代 + auth-gate 认证门 |
| 端口 | 宿主 https://\<IP\>:8443（`--web-port` 可改）；SSH 默认不发布（`--ssh-publish` 可选 2222→22） |
| 配置 | 单一配置源 /etc/devbox/config.yaml（部署侧 deploy/generated/config.yaml 挂载）；模板 config/config.example.yaml |
| 下游依赖 | devbox-gw、devbox-dsh 均 FROM devbox-ssh:ssh（digest 固定） |
| 测试 | tests/run-tests.sh（bats 14 文件/111 用例，见 03-验证记录）；CI .github/workflows/devbox-ssh-build.yml |

## 3 文档族索引（v22 上收终态）

| 文档 | 路径 |
|---|---|
| 使用手册 | docs/使用手册/devbox-ssh-使用手册.md |
| 验证记录 | docs/方案/devbox-ssh-03-验证记录.md |
| 变更记录 | docs/方案/devbox-ssh-04-变更记录.md |
| 差距与待办 | docs/方案/devbox-ssh-02-现实差异.md |
| 环境记录 | docs/agent/环境-213.md |
| 执行记录 | docs/tasks/执行记录.md |

## 4 svc 使用简章（v24 · 决议 D）

> v24 共用框架（入口/动作矩阵/services.yaml 派生/插件机制/退出码契约）详见 devbox-gw-01-方案.md §8；本节只记本方案差异点。事实源：`solutions/devbox-ssh/deploy/svc.d/{files,sshd,ttyd}.sh`。

- **服务清单**：services.yaml 派生条目 `devbox-ssh`（容器 devbox-ssh，L1 tcp-listen 8443）；svc.d 插件另有三个**插件专属服务** files / sshd / ttyd（不在 services.yaml，插件全权管理，默认 compose 类实现拒绝代劳）。
- **插件差异点**：三插件均实现 help 正文（`svc help files` 等）与 status 探针——sshd = sshd 进程存活 + 容器内 22 端口监听双检（DEPLOY_SSH_PORT=0 不发布宿主端口时仍容器内探测）；ttyd = 容器内 7681 HTTP 可达（200/302 在服；Caddy /term 反代 127.0.0.1:7681）；files = filebrowser 双视图端口（数据视图 8081 读写 / 系统视图 8082 只读，容器内 127.0.0.1，经 WEB_PORT 反代 /file-share、/sys-share）HTTP 可达。
- **常用口径**：`cd <部署目录> && bin/svc devbox-ssh status|test|logs`（栈级）；`bin/svc files help` 看插件正文；自检 `bin/svc devbox-ssh test --level L1`（results.json 契约与 L1/L2 分级见 devbox-gw-01-方案.md §9）。

## 5 修订历史

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-15 | v22 上收首版：正文速览+文档族索引；附录A~D 由原方案内 01-功能全景矩阵 / architecture/design / mounts / 00-v21方案书 整篇并入（原貌保留，仅修正文末失效文档路径） |
| v1.1 | 2026-12-16 | v24 SV-5 落档：新增 §4 svc 使用简章（services.yaml 条目 devbox-ssh + files/sshd/ttyd 插件专属服务差异点）；原 §4 修订历史顺延 §5 |

## 附录A 功能全景矩阵（原 solutions/devbox-ssh/docs/01-功能全景矩阵.md，整篇并入）

## FM-001 功能全景矩阵

> 文档编号：FM-001 · 版本：v1.0 · 日期：2026-12-01 · 作者：zeek.zhao（AI 维护） · 评审：需求方已确认（M32 全案） · 状态：已发布
> 修订历史
> | 版本 | 日期 | 变更 | 批准 |
> |---|---|---|---|
> | v1.0 | 2026-12-01 | 初版：M1–M31 全功能登记（M32 任务 2） | zeek.zhao |

追溯约定：功能行必须可追溯到里程碑（来源）、配置项（.env 键）、冒烟用例（B 编号）、文档章节。本表为唯一登记处（DC-001 §5）。

| 功能域 | 功能点 | 里程碑 | 配置项(.env) | 冒烟用例 | 文档引用 |
|---|---|---|---|---|---|
| 基础镜像 | 五阶段多阶段构建（toolchain-build 分离） | M2 | — | B1.x | AD-001 §3 |
| 工具链 | node/go/pnpm/bun/dsh + rg/tmux/age/fzf/vim/lf/yq/hadolint/repo 等三十件 | M2/M13 | — | B1.1–B1.4 | usage §3 |
| 六服务路由 | Caddy 统一入口：首页/终端 ttyd/文件 filebrowser/DSH/Magpie | M2/M3/M11 | WEB_PORT | B2.1/B2.4–B2.7 | usage §4 |
| 认证门 | 登录页+会话 Cookie+裸路径 308 重定向 | M3/M15 | DEV_PASSWORD | B2.2/B2.3 | usage §4.1 |
| 随机密码 | DEV_PASSWORD 留空随机 24 位，写入 .env 固化重启不变，来源标注 | M29 | DEV_PASSWORD | B3.1 | usage §4.2 |
| SERVICES.md | 一页凭证/入口全览（600 权限） | M3/M18 | — | B4.1/B4.3 | usage §2 |
| DSH 集成 | /dsh/ 反代+token 登录链接 url.txt | M11/M12 | ENABLE_DSH | B2.5/B4.2/B4.4 | usage §5 |
| DSH 信任链 | 多来源逐个 --trusted-host（PUBLIC_URL/容器 IP/tailscale0/额外项），清单落盘 trusted-hosts.txt，禁通配符 | M29/M30 | PUBLIC_URL, DEVBOX_EXTRA_TRUSTED_HOSTS | B4.2b/B4.2c | usage §5.1, security-ops |
| Magpie 面板 | Agents/Sessions/Library/Routing/Gateway 五区 + ?k= key 兑换 | M12/M17 | ENABLE_MAGPIE | B2.7/B3.3/B4.4 | usage §5 |
| DSH 通知 | dsh-web-notification 集成（DASH 清单登记；M33 调研确认满足桌面弹窗需求，权限指引见 troubleshooting） | M28/M33 | — | — | usage §7, troubleshooting |
| SSH | sshd 2222→22 + zsh + sudo NOPASSWD | M2/M3 | SSH_PORT | B2.8/B3.2 | usage §6 |
| tmuxs 预设 | dev 四窗/临时模式/补窗 | M9/M10 | — | B5.1/B5.2 | usage §6 |
| Tailscale | 首启自动登录+100.x 固定名+API 同名清理 | M7/M20 | ENABLE_TAILSCALE, TS_HOSTNAME, TAILSCALE_API_KEY | B4.6/B6.2 | tailscale-access.md |
| Tailscale 信任探测 | ts-hosts 探测（jq 脚本）+.done 等待落盘+缓存持久化（W5 已移除 exit-node 开关） | M33/M34/W5 | ENABLE_TAILSCALE | B4.2d/B4.2e/B4.2b/B4.2c | usage, tailscale-access.md |
| 密钥加密 | age 五脚本（keygen/encrypt/pack/decrypt/restore） | M4 | — | — | backup-secrets.md |
| Magpie 备份 | magpie-backup 真实上传+解密回读 | M14/M18 | MAGPIE_BACKUP_REPO, MAGPIE_BACKUP_PASSPHRASE | B6.3 | backup-secrets.md |
| dsh-market 备份 | gist 数据备份 | M16/M20 | DSH_MARKET_GIST | — | backup-secrets.md |
| 升级 | upgrade.sh 组件 ARG 化+--check+重启日志安全（D1 修复） | M18/M28/M30/M31 | — | B6.4 | upgrade.md |
| apt 离线就绪 | 交付态索引免 update | M22 | — | B6.1 | maintenance.md |
| Playwright 依赖 | chromium-headless-shell 系统依赖预装 | M28 | — | — | Dockerfile final 段 |
| 健康检查 | compose healthcheck（容器内自检 login） | M24 | — | B6.6 | maintenance.md |
| 同名实例 | 同名容器冲突→交互改名/无 TTY 拒绝 | M24/M28 | — | B7.2 | troubleshooting |
| 交互安装 | install.sh 全程交互必答（端口/密码/摘要/密钥路径），无 TTY 明确报错退出，--yes 已移除 | M26/M28 | 全部键 | B7.x/B8.x | usage §1 |
| CI 门禁 | 构建/扫描/冒烟 33 项/周维护/GHCR 清理 | M6–M25/M29 | — | 全部 | testing.md §3 |
| E2E 浏览器 | agent-browser+Chrome 真实浏览器 E1~E8（LOCAL-ONLY） | M31 | — | — | testing.md §4 |
| 凭据视图 | SERVICES.md 唯一凭据输出（gen-services-md.sh 即用链接双列；启动/安装完成打印全文） | M35 | PUBLIC_URL, ENABLE_TAILSCALE, MAGPIE_WEB_KEY | B9.1/B9.2/B9.3/B9.4 | usage, caddy-proxy.md |
| 依赖更新开关 | CI AUTO_UPDATE_DEPS（手动触发 input 可覆盖；0=固定版本仅重建） | M35 | AUTO_UPDATE_DEPS | workflow 摘要 | caddy-proxy.md, upgrade.md |
 Magpie 每日自动备份（M19）+ dsh-market gist 定时备份（M33，ENABLE_MARKET_BACKUP=1，日志 /run/devbox/backup-logs/market.log） | M19/M33 | ENABLE_MAGPIE_BACKUP, ENABLE_MARKET_BACKUP | — | usage §备份 |
| E2E 无头浏览器 | Playwright E2E E1/E3/E4 + E5 信任链一致性进 CI 门禁 | M33 | — | e2e-browser job | testing.md §4 |
| 瘦身 | web 档案无双份 node_modules | M23/M25 | — | B6.5 | design.md |

参考文档：`docs/规范/00-文档管理规范.md`（总索引）、`docs/方案/devbox-ssh-04-变更记录.md.md`（逐里程碑记录）、`docs/本文附录B`。

## 附录B 总体架构与决策索引（原 solutions/devbox-ssh/docs/architecture/design.md，整篇并入）

## DevBox 架构设计

> 文档编号：AD-001 · 版本：v1.0 · 日期：2026-11-28 · 作者：zeek.zhao · 状态：已发布 · 维护章节：架构

### 1 范围

DevBox 镜像与运行时的整体架构、关键设计决策（D 系列索引）与数据流。

### 2 总体结构

```
宿主 ──8080──> Caddy(统一入口/鉴权网关 auth-gate) ──> HomePage(3000) / ttyd(7681) / filebrowser(8081)
                                             ├──> DSH web(3081)      [ENABLE_DSH=1]
                                             └──> Magpie 面板(3430)/网关(3425, /v1/* 直通)  [ENABLE_MAGPIE=1]
宿主 ──2222──> sshd(22, 禁 root)
tailscaled(用户态) ──> Tailscale 网状网（state 卷持久化）
```

### 3 镜像分层（Dockerfile 多阶段）

| 阶段 | 内容 |
|---|---|
| xray-src | 从 Xray 官方 distroless 镜像提取静态二进制（零编译依赖） |
| base | ubuntu:24.04 + 阿里云 apt + 中文/locale + 企业 CA 注入（http bootstrap→CA→https，R10）；系统软件包按类别分块（A1 系统基础 / A2 网络终端 / A3 文件文本 / A4 Shell监控 / A5 C&C++链 / A6 开发库 / A7 现代CLI / A8 版本控制 / A9 数据库客户端 / A10 Python 运行时） |
| devtools | Python lint/test 工具集（ruff/mypy/isort/pylint/flake8/black/pytest 等），装到隔离 prefix `/opt/pytools/local`，final 以 PATH/PYTHONPATH 激活；**数据科学栈按 A 精简档排除**（TensorFlow/opencv/jupyter 用 venv 按需装） |
| toolchain-build | NVM+Node LTS+pnpm、Go、DSH CLI（`DSH_NPM_SPEC` ARG）、bun、DSH 插件档案（jq 剔除不可装插件+`--allow-build`）、auth-gate 编译；按类别 B1~B7 分组 |
| config | zsh/oh-my-zsh/ys 主题、tmux(oh-my-tmux+tmuxs)、vim-fast 编译+中文帮助、LazyVim、字体；按类别 C1~C5 分组 |
| vim-fast | vim 8/9 编译版 + websimple 配置 + 中文帮助（D1~D4） |
| services | ttyd/filebrowser/caddy/homepage(ghcr 镜像提取)/tailscale/yq/hadolint/repo/magpie；按类别 E0~E8 分组 |
| final | 汇总（F1~F5）+entrypoint+render-config+config/{manifest,values.default,vpn,devbox}（配置由挂载渲染，镜像不存凭证） |
| VPN 叠加 / deploy | Xray+render-config+内置默认配置+维护脚本+冒烟测试；按类别 G1~G3 分组，两处步骤严格一致 |

**软件来源**：base/devtools 的补充软件参照 `docker-sample/docker/ubuntu24.04` 的分类（A 精简档）。安全红线不引入：sample 的 SSH 空密码（`PermitEmptyPasswords yes`/`passwd -d root`）、硬编码公司内网 hosts、固定弱密码用户；与 devbox 随机密码鉴权冲突。

**体积优化**：每个产生缓存的阶段（apt/npm/pnpm/bun/go/pip/chrome）在 RUN 末尾清理包管理器缓存、`/var/lib/apt/lists/*`、`/tmp` 下载物与 `.git` 历史；VPN/deploy 叠加段合并为单一 RUN 减少层数。

### 4 关键设计决策索引

| 决策 | 摘要 | 详情 |
|---|---|---|
| D1 auth-gate | Caddy 无原生 Session 鉴权→自研 Go forward_auth+HMAC Cookie（7 天） | docs/规范/01 |
| D12 反代时序 | Caddy 先监听→dsh/magpie 后启动；`--public-url/--trusted-host` 过 fence | TD-003/PL-003 |
| D15/D18 fence 同源化 | dsh 改写 Origin、magpie 改写 Origin/Referer 为 listen origin | TD-005/TD-006 |
| D16 /api 分流 | magpie XHR 绝对路径按 Referer 归属，与 homepage /api 区分 | TD-006 |
| D26 web-profile | web 档案由构建期模板首启播种（22 插件） | TD-006 |
| D27/D28 | pnpm store 固定；插件版本自动匹配三形态判定 | TD-007 |
| D29 Tailscale | auth key 由 values.yaml 渲染落位 + state 命名卷免重登录 | TD-008/GD-003 |
| D6/D9/D10 | GHA 缓存 CI；filebrowser scope 相对；homepage 键名式服务 | TD-002~004 |

### 5 数据与生命周期

| 数据 | 位置 | 生命周期 |
|---|---|---|
| 用户数据 | `./data` → `/home/dev/data` | bind 持久 |
| Tailscale 身份 | 卷 `devbox-tailscale` | 卷持久（重建免登录） |
| 登录态 | `/var/lib/devbox/cookie-secret` | 容器层（可挂载持久化） |
| 凭证值 | 宿主 `config/values.yaml`（挂载只读进容器） | 渲染落位到容器内家目录/服务目录；重启即重新渲染 |

### 6 安全边界

- 镜像与仓库不含任何凭证（仅 `values.default.yaml` 无凭证默认值）；`values.yaml` 与 Tailscale state 永不入库，异地副本只存私有 backup 仓。
- dev/123、root/root 为本地测试弱密码（compose 可覆盖）；公网部署必改+启用 Tailscale 内网访问。
- fence 同源化仅限容器内部 Caddy→dsh/magpie 链路，不放宽对外鉴权（auth-gate 全局拦截在前）。

### 7 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-11-28 | 首版发布（M12 文档体系重组，D 系列索引化） |

## 附录C 挂载与服务端口映射（原 solutions/devbox-ssh/docs/mounts.md，整篇并入）

### 容器 devbox

| host 源 | 容器路径 | 模式 |
|---|---|---|
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/tools/runtime/magpie-restore.sh | /usr/local/bin/magpie-restore.sh | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/data/media | /home/dev/files/media | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/entrypoint.d | /usr/local/bin/entrypoint.d | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/tools/runtime/magpie-backup.sh | /usr/local/bin/magpie-backup.sh | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/mcp-servers | /opt/mcp-servers | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/config/vpn/Caddyfile | /opt/devbox/config/vpn/Caddyfile | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/data | /home/dev/data | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/config | /run/wb-config | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/tools/runtime/gen-services-md.sh | /usr/local/bin/gen-services-md.sh | ro |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/tools/runtime | /usr/local/share/devbox/tools/runtime | ro |
| devbox_magpie-data (volume) | /mnt/magpie-data | rw |
|  |

### 容器 devbox-magpie

| host 源 | 容器路径 | 模式 |
|---|---|---|
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/mcp-servers | /opt/mcp-servers | ro |
| devbox_magpie-data (volume) | /data | rw |
| devbox_magpie-config (volume) | /config | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/data/.dsh | /data/.dsh | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/data | /mnt/devdata | rw |
| /home/jenkins/zeek_work/ai-docker/solutions/devbox/magpie | /opt/magpie-glue | ro |
|  |

### 容器 devbox-gw

| host 源 | 容器路径 | 模式 |
|---|---|---|
| devbox_tailscale-state (volume) | /var/lib/tailscale | rw |
|  |

### 服务端口映射（devbox-gw 共享网络栈）

| 服务 | 监听 | 反代入口（tsipv 主 / tsipv4 补充） |
|---|---|---|
| portal(auth-gate) | 127.0.0.1:9090 | `/` `/sso-*` `/console*` |
| caddy 汇聚 | :8080 (TS ipv4) / MagicDNS 443 | `https://<ts域名>/<path>` 与 `http://<100.x>:8080/<path>` |
| dsh web | 127.0.0.1:3081 | `/dsh/*`（ENABLE_DSH=1） |
| magpie web | 127.0.0.1:3430 | `/magpie/*`（ENABLE_MAGPIE=1） |
| magpie gateway | 127.0.0.1:3425 | `/v1/*` |
| ttyd 终端 | 127.0.0.1:7681 | `/term/*` |
| filebrowser | 127.0.0.1:8081，root=/home/dev/files | `/file-share/*`（媒体见 `/home/dev/files/media`） |
| sys-share | 127.0.0.1:8082 | `/sys-share/*` |
| vless/xray | 10000/10001 | `/vless*` `/vws*` `/v1/*`(xapi) |
| homepage | 127.0.0.1:3000 | portal 菜单 |
| workbuddy console（可选） | 18900/18990 | `/console*` |

### 关键挂载说明
- `data/.dsh`：DSH home 宿主共享目录；devbox 侧 `/home/dev/.dsh` 软链至此，magpie 侧挂于 `/data/.dsh`。
  v6.5 起两容器统一以 uid/gid=1000（dev）运行，杜绝 root 属主漂移；`settings.yaml` 为 600。
- `data/media`：媒体目录，挂到 devbox `/home/dev/files/media`（filebrowser 根内，浏览器直接可见）。
- `magpie` 入口脚本：v6.5 起整目录挂载 `./magpie → /opt/magpie-glue:ro`（单文件挂载在 git 更新后会
  因 inode 更换而陈旧，曾致旧入口缺 settings.yaml 恢复逻辑）。

## 附录D v21 方案书（原 solutions/devbox-ssh/docs/00-v21方案书.md，整篇并入）

## devbox-ssh 方案书（IMG-V21 · 已批准稿合并）

> 状态：需求方已批准（2026-12-13 口径：并列新目录 / SSH 复用 2222 / 复用 ai-docker-main common 脚本）
> 版本：v1.0 · 2026-12-13 · 维护人：zeek.zhao · 对话依据：v21 方案讨论稿 + v21.1 更新稿

### 1. 范围

单容器 Devbox-SSH 方案重构：镜像内嵌全部方案文件；`/etc/devbox/config.yaml` 唯一配置源；对外仅暴露 Caddy 页面端口与可选 SSH；配置阶段产出各服务配置、启动方式与分服务测试。不含 Magpie / Tailscale / DSH。

### 2. 设计决策（需求方确认记录）

| # | 决策 | 依据 |
|---|---|---|
| D1 | 并列新目录 `solutions/devbox-ssh/` | 原工程目录已删，不覆盖现有目录 |
| D2 | SSH 复用 2222（`${SSH_PUBLISH:-}:22`，宿主侧可覆盖） | 需求方 2026-12-13 |
| D3 | 备份仓操作复用 `ai-docker-main/common/{backup-lib,config-lib}.sh`（内嵌为 `lib/`） | 需求方 2026-12-13 |
| D3-修订 | 2026-12-15 拍板（BK-05 单仓迁移）：`lib/backup-lib.sh` 改**薄壳**（候选链转发仓库根 common 或 /kit/common 正源），`lib/config-lib.sh` 本地副本删除；镜像内需 COPY common/（接线遗留待执行，见 docs/tasks/执行记录-W1-BK.md）。保留口径（BK-03）：目录型快照 `<子域>/<主机名>/<时间戳>`，BK_KEEP 默认 5 份滚动，同子域双主机名互不覆盖 | BK-05/BK-03 |
| D4 | 端口面默认 8443（8000=magpie-gw、8080=旧栈，避让） | 方案讨论稿 |
| D5 | init 交互：备份仓（确认 repo/path，不给即退出）/ 本地（随机密码逐项确认可改，可选推送+哈希比对，本地 ≡ 远端） | 需求方 2026-12-13 |
| D6 | 按服务分类测试：`verify <service>`，安装/启动成功自动 `verify all` | 需求方 2026-12-13 |

### 3. 架构

- 分层：复用 v20 引擎与 core→toolchain→base 产物；本方案仅一层 `app`（FROM base digest）→ `devbox-ssh:app-<hash12>`（滚动别名 `devbox-ssh:app`；镜像名已统一 devbox-ssh，2026-12-14 拍板 B-5）。
- 入口序列：`load_config`（04）→ vpn（05）→ base（10）→ source-policy（08）→ filebrowser（30）→ homepage（40）→ caddy（10 的 start_caddy，hosts 多站点）→ services（80）→ verify_all（90-verify）→ wait_forever（90-smoke）。
- 多站点：config `network.hosts` 渲染 Caddy 站点地址行（gw 同款形态），SAN 幂等重签；空列表回落 `:PORT` 通配。
- 最小暴露：compose 单服务、零挂载（备份仓模式）；服务全回环监听，统一 Caddy 门面。

### 4. 验收口径

- init 两模式各跑通；本地/远端哈希一致。
- 坏配置拒绝启动（04/gel-all 校验）。
- `verify all` 全 PASS；bats 三套随镜像可跑。
- 端口清单仅 8443 + 可选 22。

### 5. 里程碑

M1 骨架与核心链（本提交）→ M2 init 交互实证 → M3 启动序列容器实证 → M4 最小暴露与端口避让实证 → M5 verify/bats/CI → M6 验收全链回归 + 手册。

### 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-13 | 首版（合并方案批准稿落盘；M1 骨架同批交付） |
| v1.1 | 2026-12-15 | §3 分层行镜像名统一 devbox-ssh（devbox:v21-<hash>→devbox-ssh:app-<hash12>+滚动别名，2026-12-14 拍板 B-5 / IMG-01，引擎实际 tag 形态同步更正） |
| v1.1 | 2026-12-15 | v23 整理：自顶层 docs/ 更名迁入 docs/方案/（原 01-方案总览 → 01-方案），加「理想态」定位行 |
