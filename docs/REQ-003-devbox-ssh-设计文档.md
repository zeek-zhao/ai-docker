# REQ-003 · devbox-ssh 方案独立设计文档

> 版本：v1.0 · 日期：2026-12-14 · 作者：zeek.zhao · 状态：首版（按仓库 2026-12-14 实况勘查撰写）
> 全局需求序号：**REQ-003**（序号表见 §10.1）· 方案目录：`solutions/devbox-ssh/`
> 取证口径：全文关键论断附 `file:line`（索引见附录 A）；未实况勘查到的信息一律标注「待勘查」，未执行事项标注「待执行」，未获需求方确认事项标注「待确认」。

## 1 范围

### 1.1 适用范围

- 本文档规定 **devbox-ssh 方案（REQ-003）** 的独立设计：方案定位与边界、架构与组件、方案间关系、部署形态、接口契约、测试与验证、与全局需求序号的映射及工程遗留问题。
- 适用对象：`solutions/devbox-ssh/` 方案目录全部内容——分层镜像定义（`Dockerfile.app`、`layered/`）、唯一配置源契约（`config/`）、容器入口与启动分段（`entrypoint.sh` + `entrypoint.d/`）、v21 工具族（`tools/v21/`）、运行时工具（`tools/runtime/`）、运维工具（`tools/ops/`）、公共库内嵌副本（`lib/`）、部署面（`deploy/`、`deploy-kit/`、`docker-compose.yml`、`deploy-up.sh`）、测试（`tests/`）与方案文档族（`docs/`）。
- 方案现行形态为 **v21 重构版**（IMG-V21，2026-12-13 目录接管，commit `af5434a`）：镜像内嵌 + 单一配置源 + 最小暴露（`README.md:1-3`、`solutions/devbox-ssh/AGENTS.md` v21 硬性口径）。

### 1.2 不在本文范围

- 模型/MCP 网关能力（归 REQ-002 magpie-gw）、定制 MCP 服务供给（归 REQ-001 mcp-gw）、公网 Tailscale 代理通道的实现（归 REQ-005 devbox-ts，本文仅写接口引用）、DSH 应用层（归 REQ-004 devbox-dsh）。
- 各方案共性能力的通用规范：备份仓公共库契约（docs/13.1）、配置渲染通用库（docs/13.2）、通用还原流程（docs/15）、镜像分层引擎机制（`common/layered-image-build/README.md`）——本文只引用不重复。
- 代码实现与整改执行：本文档为设计文档，docs/16 G 清单的执行归属见 §10.2（引用不重复）。

## 2 规范性引用文件

| 引用 | 说明 |
|---|---|
| `AGENTS.md`（仓库根） | 全局规范：仓库地图、镜像依赖链、测试随方案目录、诚实性（§3.5）、配置单一来源（§3.6）、文档 ISO 条款编号（§4） |
| `solutions/devbox-ssh/AGENTS.md` | v21 方案内硬性口径：单一配置源、纯化边界、最小暴露、测试随镜像、备份仓经 backup-lib、临时脚本治理 |
| docs/01-方案总览.md | 术语表、devbox 系方案拆分与退役走向（v19 IMG-LAYER-002 拆分口径） |
| docs/10-CI流水线设计.md 及 10.1～10.5 | 一目录一工作流、tag 通道、改造清单（本文 §9.4 引用，不重复） |
| docs/13.1-备份与快照库.md | bk_* 备份仓 API 库契约；devbox-ssh `config-push`/`config-fetch` 为方案侧封装（§8.5 引用） |
| docs/13.2-配置渲染与校验库.md | render-config 渲染/校验通用设计（§5.2 引用） |
| docs/14-重复代码清理方案.md | backup-lib/config-lib 副本收敛（D2/D3）、游离配置处置（D5）——遗留问题摘录见 §11.2 |
| docs/15-通用一键还原设计规范.md | 三级还原规范；devbox-ssh 侧衔接见 §7.4 |
| docs/16-代码解决方案设计规范.md | 方案标准目录树、配置/测试/分层/docs 四维达标结论与 G 清单（§10.2、§11.1 引用） |
| docs/18-devbox-stack移除方案.md | 生产部署链归属、kit 与部署壳并存事故源（§7.2、§11.3 引用） |
| docs/19-Key统一管理规范.md | devbox-ssh 相关 key 登记行（§8.5、§11.4 引用；值零出现） |
| docs/REQ-004-devbox-dsh-设计文档.md | 下游方案对基座的依赖口径（§6.1 对照） |
| `docs/00-v21方案书.md`（方案内） | v21 已批准稿：范围、D1~D6 需求方确认决策、架构与验收口径 |
| `docs/BTS-001-测试矩阵.md`（方案内） | 测试矩阵历史基线（v4.0，2026-12-10）与现行 v21 收敛差异（§9.1） |
| `docs/archive/`（仓库根） | v20 验收册三件（手动验收方案/执行验收手册/自底向上重构验收计划书）——§9.3 引用 |

## 3 术语和定义

| 术语 | 定义 |
|---|---|
| 基座（base） | 本方案的定位角色：承载操作系统底座、语言工具链与开发服务面，供下游方案叠加镜像层（§6.1） |
| 单一配置源 | `/etc/devbox/config.yaml`——运行时一切配置的唯一事实源（`config/config.example.yaml:6-35` 五段结构；方案 AGENTS 口径①） |
| 纯化边界 | v21 起本方案不包含 Magpie / Tailscale / DSH：`entrypoint.d/` 不存在 50-magpie/60-dsh/70-tailscale，工具链不得引用 `MAGPIE_*/TS_*` 变量（方案 AGENTS 口径②） |
| 最小暴露 | compose 仅发布 `${WEB_PORT:-8443}` 与可选 `${SSH_PUBLISH}:22`，新增端口须先改方案 AGENTS 并说明理由（口径③） |
| verify 分服务自检 | `tools/v21/verify` 按 caddy/direct/filebrowser/homepage/terminal/ssh/vpn 逐服务 PASS/FAIL 断言（`tools/v21/verify:3-8`） |
| 内容寻址分层 | 层 tag=内容哈希（`base-<hash12>` 等），滚动别名指最新；引擎 `common/layered-image-build/` |
| deploy-kit | 一键部署套件镜像（`devbox-ssh-kit`）：宿主机免编译、挂 docker.sock 代理执行安装（`deploy-kit/Dockerfile`） |
| vpn-sub | 本地 VPN 订阅产物目录 `/run/devbox/vpn-sub/{vless.txt,clash.yaml,singbox.json}`（§8.4） |

## 4 方案定位与边界

### 4.1 用户口径（照录）

> 「本机单体开发环境，软件较为全面，可通过浏览器访问其文件系统，并使用其 VPN 等能力。」

### 4.2 能力分解与归属

| 能力（按用户口径分解） | 承载组件 | 归属 |
|---|---|---|
| 本机单体开发环境 | 分层镜像 core→toolchain→base 产物 + dev 用户体系 + zsh/tmux/sudo（`entrypoint.d/10-base.sh`） | **本方案** |
| 软件较为全面 | toolchain/base 层工具链与运行时（上游冻结层，digest 锁定复用） | **本方案**（owner：镜像分层链） |
| 浏览器访问文件系统 | FileBrowser 双视图：数据视图 `/file-share`（读写聚合根）+ 系统视图 `/sys-share`（只读快照/bind） | **本方案** |
| VPN 等能力 | Xray（VLESS-WS 主 / VLESS-XHTTP 回退）+ 本地订阅产物 vpn-sub | **本方案** |
| 统一入口面板 | Caddy 单端口统一反代 + HomePage 导航首页 + ttyd Web 终端 + sshd | **本方案** |
| 模型网关 | magpie-gw | REQ-002 |
| 定制 MCP 供给 | mcp-gw | REQ-001 |
| 公网 TS 代理通道 | devbox-ts sidecar | REQ-005（拍板形态见 §4.4） |
| DSH 应用层 | devbox-dsh（FROM 本方案 ssh/base 层） | REQ-004 |

### 4.3 边界界定

- **本方案 = 单体开发环境基座 + 镜像分层链 owner**：`core→toolchain→base` 三层为 v20 冻结产物（`layered/config/layers.yaml:3`），本方案以其 digest 为基叠加唯一活跃层 `app`（`layers.yaml:12`）；下游 devbox-dsh、devbox-ts 均自本方案镜像链派生（§6.1、§6.2）。
- **服务面归本方案**：SSH（sshd :22）、FileBrowser（8081/8082）、HomePage（3000）、ttyd（7681）、Xray（10000/10001）、Caddy 门面（WEB_PORT）全部容器内回环监听，仅经 Caddy 单端口对外（`docs/00-v21方案书.md` §3「最小暴露」）。
- **非本方案**：模型网关、MCP 供给、公网 TS 通道、DSH 应用层各归其序号方案；v21 纯化后 `entrypoint.d/` 实存 10 段（04/05/08/10/20/30/40/80/90-verify/90-smoke），无 magpie/dsh/tailscale 段——任务简报所列「95-config-sync」段不存在，配置同步由 `tools/v21/config-push`/`config-fetch` 与 compose env `CONFIG_FROM_BACKUP` 承担（`docker-compose.yml:18`），以实况为准。
- **端口口径**：对外页面端口为 `${WEB_PORT:-8443}`（`config/config.example.yaml:9`；8000 为 magpie-gw 占用、8080 为旧栈占用，系 D4 避让动因，`docs/00-v21方案书.md` §2）。历史口径「面板 8000」属 v20 旧栈，本文按 v21 实况（8443）撰写。

### 4.4 对 REQ-005 devbox-ts 的接口引用口径（拍板照录）

REQ-005 已拍板为「**独立方案 + 附加组件编排 + 渲染归属归位**」形态。据此本文对 Tailscale 一律写**接口引用、不内嵌实现**：

- 本方案代码域内不实现 TS 能力：`tools/`、`entrypoint.d/` 均无 tailscale 逻辑（纯化口径②；实况 grep 证实 `tools/` 与 `entrypoint.d/` 零命中）。
- TS 的功能开关与渲染函数（`features.tailscale` 开关、其渲染函数）归 REQ-005 文档域定义与维护；本方案不定义、不调用、不复制其实现。
- 残留收口项：`config/manifest.yaml:65-86` 与 `config/values.default.yaml:27-32` 仍保留 `tailscale-api-key/auth-key/hostname` 渲染目标（v21 纯化清了工具链、未清 config 层）——该渲染目标的归属归位随 REQ-005 拍板处置，见 §11.6-4（**待确认**）。

## 5 架构与组件（勘查实况）

### 5.1 目录与分层构建

- 方案根实存：`Dockerfile.app`、`docker-compose.yml`、`deploy-up.sh`、`deploy/`、`deploy-kit/`、`layered/`、`config/`、`entrypoint.sh`、`entrypoint.d/`（10 段）、`lib/`、`tools/{v21,runtime,ops}/`、`scripts/`、`tests/`、`docs/`。
- **单层链**：`layered/config/layers.yaml` 定义 `image: devbox`、`chain: [app]`（:11-12），`app` 层 `dockerfile: Dockerfile.app`、`from_arg: BASE_LAYER_TAG`（:15-16），基镜像为 v20 base 层 digest 固定 `ghcr.io/<owner>/devbox@sha256:0f460c97…cb5fa`（:18，2026-12-12 构建产物）。
- 镜像命名实况（三形态并存，G-24 族问题，§11.6-1）：layers.yaml `image: devbox`（:11）；CI `IMAGE: devbox-ssh`（`.github/workflows/devbox-ssh-build.yml:21`「方案名=镜像名（v21 命名规范）」）；README/oneclick 示例 `devbox:v21`（`README.md:22,32`、`deploy/oneclick.sh:13`）。
- 构建入口 `scripts/build.sh`：注入宿主企业私有 CA 至 `layered/context/ca/`（:17-25）→ 确保 render-config 二进制（:29-33）→ 委托共享引擎 `common/layered-image-build/scripts/build-layer.sh devbox-ssh <LAYER>`（:36）。
- 遗留文档漂移：`layered/README.md` 仍写四层链 `core→toolchain→base→ssh` 与镜像名 `devbox-ssh`（IMG-LAYER-002 v2.0 旧稿），与 layers.yaml 单层 `app` 不一致——以 layers.yaml 为唯一口径（G-24 登记，README 刷新**待执行**）。

### 5.2 唯一配置源与渲染链

- 配置模板 `config/config.example.yaml` 五段：`identity`（:6）/ `network`（web_port:8443 :9、ssh_bind:"" :10、hosts 列表 :11、tls self-signed :15）/ `auth`（portal_password :17、users[dev,root] :18-21，dev 可附 `ssh_pubkey`，给了则 SSH 关闭密码登录 :21）/ `services`（filebrowser/homepage/terminal/portal_auth + vpn{enabled,uuid,sharecode} :24-32）/ `backup`（repo/branch/path :33）。入库仅占位（CHANGE_ME），真身经 init 生成本地文件或备份仓拉取，含明文凭据**严禁提交**（§11.6-5 游离配置事故见 docs/14 D5）。
- 启动渲染：`entrypoint.d/20-render.sh:6-39`——`render-config`（Go 渲染器，源 `scripts/render-config/main.go`）以 `config/manifest.yaml` + `values.default.yaml`（容器内无 `WB_CONFIG_DIR/values.yaml` 时兜底）执行 `check`→`apply` 两段；`WB_STRICT_RENDER=1` 时渲染失败即退出（:32-35）。渲染失败非 STRICT 时降级继续（告警日志）。
- 配置派生：`entrypoint.d/04-config.sh` 加载唯一源并派生 `WEB_PORT`（:31，缺省 8443）、`SSH_BIND`（:32，空=不发布）、`CADDY_HOSTS`（:33）、`LAN_IP=hosts[0]`（:35，m25715 卡片/证书 SAN 宿主 IP）、服务开关（:40-42）、`VPN_ENABLED/VPN_UUID`（:43-44）、备份仓三元组；缺配置文件即报错退出并提示 init（load_config 守卫，`entrypoint.sh:54`）。

### 5.3 启动链（entrypoint.sh）

入口路由（`entrypoint.sh:68-71`）：`init` / `config-push` / `config-fetch` 直达 `tools/v21/*`；`sh|bash|verify` 透传。主序列（:54-63）：

```
load_config(04) → start_vpn(05) → start_base(10) → start_source_policy(08)
→ start_filebrowser(30) → start_homepage(40) → start_caddy(10 内)
→ gen_services(80) → verify_all(90-verify) → wait_forever(90-smoke)
```

### 5.4 服务面组件

| 组件 | 监听（容器内） | 要点 | 证据 |
|---|---|---|---|
| Caddy 门面 | `:{$WEB_PORT:8443}` | 单端口统一反代；自签固定证书 `/var/lib/devbox/tls/{cert,key}.pem`（SAN=devbox/localhost/127.0.0.1/LAN_IP/hosts 逐项，幂等重签）；无会话门（m25967，UI 登录即各自凭证）；多站点 hosts 渲染站点地址行 | `config/vpn/Caddyfile:11-12`、`entrypoint.d/10-base.sh:155-268`（start_caddy） |
| ttyd Web 终端 | 127.0.0.1:7681 `-b /term` | dev 身份运行，包 tmux main 会话 zsh | `10-base.sh:133-137` |
| sshd | 容器内 :22 | `50-devbox.conf`：PasswordAuthentication yes / PermitRootLogin no（:118-120）；dev 附 ssh_pubkey 时关密码登录（config 口径）；HOST_UID/GID 对齐宿主 | `10-base.sh` |
| FileBrowser 数据视图 | 127.0.0.1:8081 `-b /file-share` | 聚合根 `FB_ROOT=/home/dev/files`（:108）：data/workspace bind rw、workbuddy ro（仅 workbuddy profile 挂载，非该 profile 时 Disallow 隐藏，DL-009，:147-154）；bind 失败回落软链占位 | `entrypoint.d/30-filebrowser.sh` |
| FileBrowser 系统视图 | 127.0.0.1:8082 `-b /sys-share` | 只读：`SYS_VIEW=/export/system` 子集 `mount --bind + remount ro,bind`（失败回落 cp -a 启动快照 chmod a-w），独立 DB、仅 download 权限、独立口令 | `30-filebrowser.sh:88-89` 及 init_sys_view 段 |
| HomePage 导航首页 | 127.0.0.1:3000 | 守护循环 + 日志轮转（v13）；DL-009 custom.js 注入 | `entrypoint.d/40-homepage.sh` |
| Xray VPN | 10000（XHTTP 回退）/10001（VLESS-WS 主） | 渲染 config.json 注入 UUID→`-test` 通过后启动；`status.json` 落运行态（:50-53）；未启用时 `{"enabled":false}` | `entrypoint.d/05-vpn.sh:17-18,42-59` |
| 源策略探测 | — | npmmirror/GitHub 端点探测矩阵→mirror/official/mirror-fallback；产物 `source-policy.env`(600)+`.public`(644)；upsert ~/.npmrc、~/.bunfig.toml | `entrypoint.d/08-source-policy.sh` |
| 产物汇总 | — | `gen-services-md.sh` 生成 `/run/devbox/SERVICES.md`（唯一凭据视图，含磁盘水位段/源策略段）；`gen-homepage-yaml.sh` 渲染 HomePage 卡片（host 取 CADDY_HOSTS 首项→LAN_IP→127.0.0.1 告警链） | `entrypoint.d/80-services.sh:8-38` |
| 冒烟守护 | — | 90-smoke 探测 3000/8081/8082 后 `wait CADDY_PID` 前台守护；90-verify 调 `verify all` 结果落 `/run/devbox/verify.log`（FAIL 不阻断守护） | `90-smoke.sh`、`90-verify.sh` |

### 5.5 工具族

- **`tools/v21/`**（4 件，镜像内 `/usr/local/share/devbox/tools/v21/`）：`init`（交互/非交互初始化，§7.3）、`config-fetch`（备份仓拉取，退出 0/1/2/3=成功/缺参/网络/schema，yq 轻校验 `identity`+`network`，`config-fetch:20-27`）、`config-push`（推送后回读 sha256 双向比对，不一致 exit 4，`config-push:17-27`）、`verify`（§8.6）。
- **`tools/runtime/`**：`gen-services-md.sh`、`gen-homepage-yaml.sh`、`vpn-sub.sh`（§8.4）、`subscription.js`（三格式订阅构建模块）、`credentials-lib.sh`（`ensure_credential` 等凭证库，弱密码告警放行）、`redeploy-clean.sh`、`gen-mounts-doc.sh`。
- **`tools/ops/`**：`env-check.sh`、`deps-drift.sh`、`update-base-image.sh`。
- **`lib/`**：`backup-lib.sh`（bk_* 公共库内嵌副本，D3 决策「复用 common、内嵌为 lib/」，`docs/00-v21方案书.md` §2 D3；v21-M6 增强为 git 读链路免凭证 + `GIT_PUSH_CRED` 推链，docs/14:65）+ `config-lib.sh`（副本，旧版缺 v20-P4.2k 修复，docs/14:69）。
- 遗留：`tools/runtime/redeploy-clean.sh` 头注释 v6.5、`cd` 指向已退役的 `solutions/devbox` 与 `deploy-state.yaml`（:8-12）——v21 目录接管后未适配（§11.6-6，**待执行**）。

### 5.6 测试资产概览

实况见 §9.1；此处仅列位置：`tests/run-tests.sh`（`bats .`，:3-4）+ `tests/v21.bats`（4 例）。

## 6 方案间关系

### 6.1 被 REQ-004 devbox-dsh 依赖（基座角色）

- 镜像依赖链（仓库根 `AGENTS.md` §2.1）：`devbox-dsh → devbox-ssh:ssh（digest 固定）→ base → toolchain → core`；devbox-dsh 的 tools 层经引擎解析上游滚动别名（其 `layers.yaml` `from_external`）。本文只登记依赖方向与基座义务：**保持 ssh 层边界与 digest 可解析**（下游 wait-digest 依赖，REQ-004 文档 §6.1）。
- 上游变化联动：devbox-dsh 构建工作流 paths 监听 `solutions/devbox-ssh/**` 并等待上游 digest 就绪——本方案 `layered/config/layers.yaml`、`Dockerfile.app`、`tools/`、`entrypoint.d/` 的变更会触发下游重建（REQ-004 `.github/workflows/devbox-dsh-build.yml:13,66-67`）。

### 6.2 对 REQ-005 devbox-ts（sidecar 端口承载）

- 拍板形态：独立方案 + 附加组件编排 + 渲染归属归位（§4.4）。devbox-ts compose 以 `network_mode: "container:${UPSTREAM_CONTAINER:-devbox-ssh}"` 加入本方案容器网络栈、自身不发布任何端口（`solutions/devbox-ts/docker-compose.yml:6-8,18`）；serve 443 → 共享 netns 内本方案 Caddy（同文件头注释）。
- 生产两容器形态（develop/devbox/local，v20 D2）：本方案栈（或 dsh 栈）主容器反向加入 devbox-ts netns，宿主端口发布写在 devbox-ts 服务上（`develop/devbox/local/compose.local.yml:9-22`；D1/D3 约束）。
- 本方案对 TS 的全部义务 = **保持 netns 可附着与端口面稳定**（最小暴露口径③）；`features.tailscale` 开关与渲染函数归 REQ-005（§4.4）。本方案遗留的 config 层 TS 渲染目标收口见 §11.6-4。

### 6.3 对 REQ-002 magpie-gw

- 端口避让：本方案默认 8443 的动因即 8000 被 magpie-gw 占用（D4，`docs/00-v21方案书.md` §2；`deploy/oneclick.sh:7` 注释「宿主 8000 已被 magpie-gw 占用，gw 下线后可改 8000」）。
- 库同源：`lib/backup-lib.sh` 与 magpie-gw 侧备份实现同源于 `common/backup-lib.sh`（2026-12-12 公共化批示；收敛计划 docs/14 D2，§11.2）。
- 历史引用（非现行依赖）：`deploy-up.sh` 遗留段仍渲染 MAGPIE_* env 并兜底 `devbox-dsh:dsh` 镜像（:24-26,33,48）——v21 纯化后本方案容器不消费这些变量，属部署壳遗留（§11.6-7）。

### 6.4 对 REQ-001 mcp-gw

无直接依赖：v21 纯化边界下本方案不含 MCP 能力；交互界面为通用浏览器/SSH，不经 MCP 通道。若经 develop/devbox/local 叠加 dsh 栈间接同宿主部署，关系由 REQ-004/REQ-001 文档域登记。

### 6.5 VPN 订阅产物（vpn-sub）的消费关系

- 产物生成：`ENABLE_VPN=1` 时 05-vpn（:55-56）与 80-services 双点调用 `tools/runtime/vpn-sub.sh --port $WEB_PORT --tls 0`（幂等）。
- 产物消费：①HomePage「VPN 订阅」卡片（`gen-homepage-yaml.sh:44-48`，href `${BASE}/vpn-sub/`）；②`SERVICES.md` 追加「VPN（本地）」段（`vpn-sub.sh:74-88`，幂等先删旧段）。实况缺口：Caddyfile **无 `/vpn-sub/` 路由**（`config/vpn/Caddyfile:15-61`），卡片链接 404——订阅产物实际经容器内文件路径交付（§11.6-3，**待执行**）。

### 6.6 调用矩阵

| 调用方 → 被调方 | 端口/通道 | 协议 | 凭证 | 归属/证据 |
|---|---|---|---|---|
| 浏览器 → Caddy 门面 | `${WEB_PORT:-8443}`（宿主发布；生产形态发布于 devbox-ts） | HTTPS（自签） | 无会话门；各服务自带登录（config users） | `docker-compose.yml:20-21`、`Caddyfile:11` |
| 浏览器 → FileBrowser 数据/系统视图 | `:8443/file-share/`、`/sys-share/`（Caddy→8081/8082 回环） | HTTP 反代 | dev 密码 / 系统视图独立口令 | `Caddyfile:41-48`、`30-filebrowser.sh:88` |
| 浏览器 → ttyd 终端 | `:8443/term/`（Caddy→7681 回环） | HTTP(WS) | dev 登录后直开 | `Caddyfile:33-38` |
| 浏览器 → HomePage | `:8443/`（Caddy→3000 回环，兜底路由） | HTTP 反代 | 无 | `Caddyfile:52-58` |
| VPN 客户端 → Xray | `:8443/vws`（VLESS-WS 主，Caddy→10001）/ `:8443/vless`（XHTTP 回退，Caddy→10000） | WebSocket/XHTTP | config `services.vpn.uuid` | `Caddyfile:16-30`、`05-vpn.sh:51` |
| SSH 客户端 → sshd | 宿主 `${SSH_PUBLISH:-}:22`（默认不发布；建议 2222，D2） | SSH | dev/root 密码或 dev `ssh_pubkey` | `docker-compose.yml:22`、`10-base.sh:118-120` |
| devbox-ts → 本方案 netns | `network_mode: container:devbox-ssh` | 内核网络栈共享 | TS_AUTHKEY（归 REQ-005） | `devbox-ts/docker-compose.yml:18` |
| init/config-push/config-fetch → GitHub 备份仓 | api.github.com REST / git 读链 | HTTPS | GH_TOKEN（四级解析）/ `GIT_PUSH_CRED`（推链，docs/19:160 行 5） | `config-fetch:21`、`config-push:19`、docs/13.1 §6.1 |
| 20-render → manifest 渲染 | 进程内 | — | 无（values 仅占位） | `20-render.sh:18-23` |

## 7 部署形态

### 7.1 镜像产物与构建

- 产物：`ghcr.io/<owner>/devbox-ssh:{latest, <yyyyMMdd>, dev-<分支>}`（CI tag 矩阵，`.github/workflows/devbox-ssh-build.yml:74-79`；main=latest+日期快照，分支=dev-<分支> 滚动）+ 部署载体 `ghcr.io/<owner>/devbox-ssh-kit:{latest, <yyyyMMdd>, dev-<分支>}`（:22 与 deploy-kit job）。
- 本地构建：`LAYER=all bash scripts/build.sh`（单层链全链解析；CA 注入 + render-config 编译，§5.1）。
- 校验：引擎回调门禁 `layered/verify.sh`；镜像内静态 bats（§9.4）。

### 7.2 部署入口与编排面（三处并存，G-02）

| 入口 | 形态 | 要点 | 证据 |
|---|---|---|---|
| `deploy/oneclick.sh` | 宿主一键脚本（人工验收推荐） | 模式 local/backup；`--web-port`（默认 8443）、`--ssh-publish`（默认不发布）、`--stop-old` 清旧栈；compose `-p devbox-ssh up -d --force-recreate`（:71）；完成打印访问清单 | `deploy/oneclick.sh:4-13,61-71`；`docs/人工验收指引.md` §1 |
| `deploy-kit/` | 套件镜像（部署机免编译） | `docker run … ghcr.io/<owner>/devbox-ssh-kit` 自动执行 `installer/install.sh`：模式选择→init 生成/备份仓拉取配置（--set 预置 web_port/ssh_bind）→产物落 `/work/devbox-data/`→compose 拉起→`verify all`（:9,80-139）；备份路径带主机短名+时间戳（`config.<短名>.<YYYYMMDD-HHMMSS>.yaml`，:26 注释）；docker inspect 自探宿主挂载源渲染绝对路径 | `deploy-kit/Dockerfile`、`deploy-kit/installer/install.sh` |
| `deploy-up.sh` | 生产部署壳（STATE→digest→compose） | `deploy-state.yaml` + `config/mirrors.lock.json` 锁 digest 注入 env → `docker compose -p devbox`（:69）；遗留：MAGPIE_*/TS_* 渲染段与 ts serve 钩子（v21 纯化未清，§11.6-7） | `deploy-up.sh:3-8,48-73` |
| `docker-compose.yml` | 单容器栈（方案内） | 仅 `${WEB_PORT:-8443}` + 可选 `${SSH_PUBLISH:-}:22`；`CONFIG_FILE` ro 挂载；healthcheck /login 200/302；`CONFIG_FROM_BACKUP=repo` 时启动前先拉取（:18） | `docker-compose.yml:20-27` |
| `develop/devbox/local/` | 仓库级部署编排面（两容器 ts+devbox） | 与 devbox-dsh compose 叠加联编；宿主端口发布归 devbox-ts（§6.2）；归 develop 域，本方案仅提供被编排的镜像与 compose | `develop/devbox/local/compose.local.yml:5-22` |

> 三处部署入口职责固定与 verify.sh 映射为 docs/16 G-02 整改项（T-18 域，§10.2）；kit 与方案部署壳共用 compose 项目名/容器名曾致生产容器整组停旧建新（事故源，docs/18:63，§11.3）。

### 7.3 配置渲染与 init

- **init 两模式**（`tools/v21/init`，退出 0/1/2/3/4=完成/中止/网络/校验/一致性，:4-9）：
  - 备份仓模式：`--backup-repo/--backup-branch/--backup-path`（或交互确认，repo/path 不给即退出 :67）→ `config-fetch` 落 `/etc/devbox/config.yaml`（:70-72）。
  - 本地模式：随机密码逐项确认可改（gen_pw openssl，:16,77-78）→ VPN UUID 自动生成（:79）→ hosts/web_port/ssh_bind/pubkey 问答（:81-86）→ 生成 YAML（600 权限，:122）→ 可选 `config-push` 推送并哈希比对（本地 ≡ 远端，:125-131）。
  - 任务简报所写「init --from-backup」旗标不存在，实况为 `--backup-repo…`，以实况为准。
- **启动期**：compose `CONFIG_FROM_BACKUP=repo` 先拉取（:18）；容器内 20-render check/apply（§5.2）；04 派生导出（:52-56）。
- 渲染器二进制 `scripts/render-config/`（Go，`main.go` 15.5KB）构建期编译、镜像内 COPY（`scripts/build.sh:29-33`）。

### 7.4 还原与 docs/15 衔接

- 现状（L4 雏形）：备份仓拉取还原 = `init --backup-repo…` 或 `config-fetch` + `verify all` 七服务门槛（docs/15:244、:274-276）。
- 规划（待执行）：`tools/v21/restore.sh` 三级还原（compose restart / up --force-recreate / down -v，docs/15:244）——该文件现不存在于 `tools/v21/`（实存仅 4 件），按 docs/15 规划**待执行**；锁与执行宿主形态 docs/15 亦标注待勘查。

## 8 接口契约

### 8.1 端口与 Caddy 路由

| 路由 | 上游（容器内回环） | 说明 |
|---|---|---|
| `/vws`、`/vws/*` | 127.0.0.1:10001 | VLESS-WS 主通道 |
| `/vless`、`/vless/*` | 127.0.0.1:10000 | VLESS-XHTTP 兼容回退（仅 auto/默认模式可用，:24 注释） |
| `/term/` | 127.0.0.1:7681 | ttyd（`/term` 308 重定向） |
| `/file-share/` | 127.0.0.1:8081 | FileBrowser 数据视图（读写） |
| `/sys-share/` | 127.0.0.1:8082 | FileBrowser 系统视图（只读） |
| `/`（兜底） | 127.0.0.1:3000 | HomePage；上游未起 `lb_try_duration 2s` 后 503 |
| 其余 | — | 404 |

证据：`config/vpn/Caddyfile:11-61`。TLS：自签固定证书对（SAN 幂等重签，`10-base.sh:155-268`）；`tls.mode: none` 可关。

### 8.2 SSH

- 容器内 sshd :22；宿主发布经 compose `${SSH_PUBLISH:-}:22` 可选（默认不发布，`docker-compose.yml:22`）；D2 拍板宿主侧复用 2222（`docs/00-v21方案书.md` §2）。
- 认证：dev/root 密码（config `auth.users`）或 dev `ssh_pubkey`（给了则关密码登录，`config.example.yaml:21`）；`PermitRootLogin no` + sudo NOPASSWD（`10-base.sh:118-120`）。
- SSH host key 三算法密钥对登记见 docs/19 表行 14（值零出现）。

### 8.3 FileBrowser 双视图

- 数据视图：聚合根 `FB_ROOT`（data/workspace rw、workbuddy ro 或 Disallow 隐藏），JWT 登录（dev 凭证）。
- 系统视图：只读 bind（失败回落物理只读快照），仅 download 权限，独立口令（`SYSTEM_VIEW_PASSWORD` 优先，凭证库生成+持久化）。
- 证据：`entrypoint.d/30-filebrowser.sh`（:88-89 启动行、:108 FB_ROOT、:147-154 DL-009）。

### 8.4 vpn-sub 三格式产物

- 产物：`/run/devbox/vpn-sub/{vless.txt, clash.yaml, singbox.json}`（600 权限）；由 `subscription.js` 的 `buildVless/buildClash/buildSingbox` 生成（W7 规则修正：alipay 去重 + singbox 补 7 差集，`vpn-sub.sh:56-70`）。
- 凭证兜底链（缺失即拒生成，:44-47）：`status.json` → `/var/lib/devbox/vless-uuid` 持久化 → values `vpn.uuid`；sharecode 空时不拼空 query（N4，:60-62）。
- 展示：SERVICES.md「VPN（本地）」段（幂等重写）；HomePage 卡片（路由缺口见 §6.5）。

### 8.5 配置与备份工具契约

| 工具 | 签名/退出码 | 证据 |
|---|---|---|
| `init` | `init [--backup-repo R] [--backup-branch B] [--backup-path P]` / `[--local --out F] [--set k=v]… [--yes]`；退出 0/1/2/3/4 | `tools/v21/init:39-49,4-9` |
| `config-fetch` | `[-r repo] [-b branch] [-p path] [-o out]`；0/1/2/3；yq 轻校验 + 600 落盘 | `tools/v21/config-fetch:10-13,20-27` |
| `config-push` | `[-r repo] [-b branch] [-p path] [-f local] [-m msg]`；推送后回读 sha256 比对，不一致 4 | `tools/v21/config-push:9-27` |
| 库 | bk_* 7 函数（token 四级解析；双库捆绑 backup-lib+config-lib 不得拆分） | docs/13.1 §6.1、:45,:110 |
| compose env | `GH_TOKEN`/`CONFIG_REPO`/`CONFIG_BRANCH`/`CONFIG_PATH`/`CONFIG_FROM_BACKUP` | `docker-compose.yml:14-18` |

### 8.6 verify / env-check 探测契约

- `tools/v21/verify [caddy|direct|filebrowser|homepage|terminal|ssh|vpn|all]`：入口直达 200（无会话门）、host#n 逐项 200/302、filebrowser 在线+JWT 登录、homepage 渲染+两层结构+href 非 127、ttyd 200、sshd 进程+SSH-2.0 banner、vpn 进程+10000 监听（未启用 SKIP）；`all` 任一 FAIL → exit 1（`tools/v21/verify:20-80`）。与 `tests/v21.bats` 共享断言口径（方案 AGENTS 口径④）。
- `tools/ops/env-check.sh [--env F] [--ports …]`：.env 关键键存在性/数值性、弱密码提示（不阻断）、宿主端口占用预检、TS_HOSTNAME 风险提示——属 v20 旧键口径（HOST_UID/ENABLE_DSH/ENABLE_MAGPIE/ENABLE_TAILSCALE 等，:27），与 v21 compose 键集（WEB_PORT/SSH_PUBLISH/CONFIG_*）不一致（§11.6-8，**待执行**）。

### 8.7 healthcheck 与运行标记

- compose healthcheck：`curl -sk https://127.0.0.1:${WEB_PORT:-8443}/login` 期望 200/302（`docker-compose.yml:26-27`）。
- 运行态标记：`/run/devbox/xray/status.json`（enabled/running/port/wsPort/path/uuid/protocol，`05-vpn.sh:50-53`）、`/run/devbox/verify.log`（90-verify）、`/run/devbox/SERVICES.md`（80-services）、`/run/devbox/caddy-hosts`（10-base）。

## 9 测试与验证

### 9.1 方案内测试资产（实存清单）

- 实存：`tests/run-tests.sh`（`cd tests && exec bats .`，:3-4）+ `tests/v21.bats` **4 例**（v21-config 关键字段可解析 / v21-caddy Caddyfile 校验含 tls 指令 / v21-verify 分服务自检 FAIL=0 / v21-entrypoint 入口与分段语法全通过）。
- 历史基线：BTS-001 v4.0（2026-12-10）登记 **14 文件/111 例**（smoke 26/sshd 4/ttyd 3/caddy 5/filebrowser 6/homepage 5/xray 5/mounts 5/entry-matrix 15/san 4/policy 11/base-image 9/layer-config 4/vpn 9）；该 14 文件集已随 v21 目录接管整体退役（commit `af5434a`：18 files changed, −1191/+31，tests/ 收敛为 v21.bats），断言口径并入 `tools/v21/verify` + v21.bats。
- 口径差异（诚实标注）：任务简报所写「tests/ 全集 119 用例基线」在仓库实况与文档中**均无出处**（实存 4 例；历史矩阵 111 例）——本文按实况撰写，简报口径以需求方澄清为准（**待确认**）。

### 9.2 分服务自检基线

- 容器内 `verify all` 为启动末段自动门槛（90-verify）；人工验收基线 `PASS=9 FAIL=0`（vpn 未启用时 SKIP，`docs/人工验收指引.md` §2 第 6 项）。
- SKIP 口径：VPN 未启用、系统视图凭证未持久化等按 verify 内建 SKIP 分支（`tools/v21/verify:59-63`）。

### 9.3 人工验收与真机

- 人工验收册：`docs/人工验收指引.md`——oneclick A/B 两模式、8 项验收表（面板登录门/凭证登录/FileBrowser/Web 终端/SSH/自检/配置回环/端口收敛）、回滚路径（compose down；旧栈 v20 镜像可重建）、FAQ（healthy 超时/401/端口占用）。
- 历史验收册（引用）：仓库根 `docs/archive/`：v20-P1-手动验收方案.md、v20-执行验收手册.md、v20-自底向上重构验收计划书.md（v20 域验收留痕，v21 域以人工验收指引为准）。
- 真机环境事实：`docs/REAL-HOST-213.md`（213 内网宿主、构建 setsid nohup 约定、宿主 bats 可用、出海链路不稳须国内镜像）。
- 端口收敛预期：宿主仅 oneclick 指定端口，无 9999/3425 等旧端口残留（人工验收第 8 项）。

### 9.4 CI 门禁（devbox-ssh-build）

- `validate`：全量 `bash -n`（含 entrypoint.d、tools/v21、lib）→ `bats -c tests/v21.bats` 计数 ≥3 → compose config 校验（`.github/workflows/devbox-ssh-build.yml:33-50`）。
- `build`：layers.yaml 解析 base digest（:66）→ Dockerfile.app 构建 + tag 矩阵推送（:68-88）→ 镜像内静态 bats（运行时用例自动 skip，:90-92）。
- `deploy-kit`：kit 镜像构建推送（上下文=仓库根 COPY common/）→ kit 冒烟（`bash /kit/common/deploy/smoke.sh /kit`）→ kit tag GC 挂 weekly patrol（:96-150）。
- 改造依据：docs/10 系（10.1~10.5 触发矩阵/tag 通道/缓存），本文引用不重复。

## 10 与需求序号映射

### 10.1 全局需求序号表（口径照录）

| 序号 | 方案 | 独立设计文档 |
|---|---|---|
| REQ-001 | mcp-gw | docs/REQ-001-mcp-gw-设计文档.md（已产出） |
| REQ-002 | magpie-gw | docs/REQ-002-magpie-gw-设计文档.md（已产出） |
| **REQ-003** | **devbox-ssh** | **本文档**（docs/REQ-003-devbox-ssh-设计文档.md） |
| REQ-004 | devbox-dsh | docs/REQ-004-devbox-dsh-设计文档.md（已产出） |
| REQ-005 | devbox-ts | docs/REQ-005-*（由对应子任务产出） |

### 10.2 整改归属口径

- 任务简报口径「docs/16 G 清单整改=T-19 域执行」与仓库实况存在拆分差异：`docs/tasks/README.md` 现行拆分中 **T-18 承接 devbox 系 G 项（G-01~08/12/13/20/23/24）**，T-19 承接网关系（G-14~19，magpie-gw+mcp-gw）——devbox-ssh 的整改执行域按实况为 **T-18**，差异不改变「引用不重复」原则，最终归属以需求方拍板为准（**待确认**；对照先例：REQ-004 文档 §10.2 同款处理）。
- 本文涉及的 docs/16 整改项（均**待执行**，T-18 域）：G-01（tools 缺 build/ 分区）、G-02（部署入口三处职责固定）、G-03（缺 docs/01-方案总览名目，现由 00-方案书承担）、G-24（镜像名沿用 devbox ≠ 方案名）。本文 §5/§7/§11 的写实内容可作整改输入，不构成完成凭证。

## 11 工程遗留问题（独立章）

### 11.1 docs/16 相关（摘录）

| 编号 | 内容 | 状态 | 本文关系 |
|---|---|---|---|
| G-01 | devbox-ssh tools 缺 build/ 分区（现 v21/runtime/ops 三分区） | 待执行 | §5.5 已写实现状 |
| G-02 | 部署入口三处并存（根 deploy-up.sh + deploy/oneclick.sh + deploy-kit/），职责须 README 固定 | 待执行 | §7.2 表即职责草案输入 |
| G-03 | docs 缺 01-方案总览名目（00-方案书承担） | 待执行 | §2 已按现行文档族引用 |
| G-22 | 备份实现各自为政，收敛 common/backup（lib 内嵌副本为唯一保留副本） | 待执行 | §5.5、§11.2 |
| G-24 | v21 链沿用镜像名 devbox ≠ 方案名 devbox-ssh，迁移待需求方确认 | 待确认 | §5.1、§11.6-1 |

### 11.2 docs/14 相关（摘录）

- **D2**：backup-lib 方案内副本 ×2（mcp-gw 与本方案 `lib/backup-lib.sh`，~95% 同源；本方案副本含 v21-M6 git 读链路增强），增强回流正源后删副本（docs/14:65,99）。
- **D3**：config-lib 副本旧版缺失 v20-P4.2k 修复，以正源（common 13967B）替换后删副本（docs/14:69,100）。
- **D5**：仓库根游离文件 `devbox-ssh-v21/config.yaml`（861B）含真实凭证，违反 AGENTS §3.6——确认备份链覆盖后 `git rm`（docs/14:86,110-113）——**待执行**；本文不复述其值（真实密钥零出现）。

### 11.3 docs/18 相关（摘录）

- 生产部署链归属：devbox 侧为 `develop/devbox/local`（两容器）+ 本方案 `deploy-up.sh`（STATE→digest→compose）；kit 仅分发形态，**生产部署不经 kit**（docs/18:63-64）。
- 事故源登记：kit 与方案部署壳共用 compose 项目名与容器名、曾把生产容器整组停旧建新（docs/18:63 引 `docs/过程记录.md:139`）——G-02 职责固定为整改方向。
- 部署壳模板化薄壳化顺序 mcp-gw → devbox-ssh → magpie-gw（docs/14 §8 计划，docs/18:93）——**待执行**。

### 11.4 docs/19 相关（摘录）

- devbox-ssh key 登记行：11（dev 密码）、14（SSH 三算法密钥对）、15（GH_TOKEN，ghp_ 前缀拆分存储）、16/17（TS authKey/apiKey——归属随 REQ-005 归位复核）、18（session.secret）、19（vpn.uuid）、20（sharecode）、GIT_PUSH_CRED（表行 5，:160）；备份 key 清单 `CONFIG_REPO=<owner>/devbox-backup`、`CONFIG_PATH=devbox-ssh/config.yaml`（:176）。轮换周期多处标「[待补充]」——**待确认**后收敛。

### 11.5 docs/15 相关（摘录）

- `tools/v21/restore.sh` 三级还原（L1/L2/L3）与锁/执行宿主形态待勘查待执行（§7.4）；`deploy-up.sh` state 通道与 `mirrors.lock.json` 锁定为 L4 雏形（docs/15:244,277）。

### 11.6 本文档勘查发现（新增，均为现状描述，不在本批整改）

1. **镜像名三形态并存**：layers.yaml `image: devbox`（:11）/ CI `IMAGE: devbox-ssh`（workflow:21）/ README·oneclick 示例 `devbox:v21`（`README.md:22,32`、`oneclick.sh:13`）——G-24 族，与下游 wait-digest 名址差同源（对照 docs/18 C-303），迁移**待确认**。
2. **layered/README 与 layers.yaml 漂移**：README 四层链 + 镜像名 `devbox-ssh` vs 配置单层 `app` + `devbox`——README 刷新**待执行**。
3. **HomePage VPN 卡片路由缺口**：卡片 href `${BASE}/vpn-sub/`（`gen-homepage-yaml.sh:44-48`）而 Caddyfile 无 `/vpn-sub/` 路由（:15-61），点击 404；订阅产物实际经容器内文件交付——补路由或改卡片语义**待执行**。
4. **config 层 TS 渲染目标残留**：`config/manifest.yaml:65-86`、`config/values.default.yaml:27-32` 仍含 tailscale 三键渲染目标，与纯化口径②不完全自洽；归属归位随 REQ-005 拍板处置——**待确认**。
5. **游离配置含真实凭证**（同 §11.2 D5）——仓库卫生项**待执行**。
6. **redeploy-clean.sh 未随 v21 适配**（§5.5）：指向已退役 `solutions/devbox` 与 `deploy-state.yaml`——适配或退役**待执行**。
7. **deploy-up.sh 遗留段**：MAGPIE_*/TS_* env 渲染与 ts serve 钩子（:24-26,60,73-）在 v21 纯化后无容器内消费方，且 10-base.sh:267 残留「启动 DSH/Magpie」日志文案——清理**待执行**。
8. **.env.example / env-check.sh 旧键口径**：WEB_PORT=8080、SSH_PORT=2222、ENABLE_DSH/MAGPIE/TAILSCALE 等键与 v21 compose（WEB_PORT 默认 8443/SSH_PUBLISH/CONFIG_*）不一致（`.env.example` 全文、`env-check.sh:27`）——刷新**待执行**。
9. **10-base 裸跑双默认**：无注入时 `WEB_PORT:-8000`（`10-base.sh:9`）与配置/compose 默认 8443 并存（CI 冒烟兼容口径）——统一默认值评估**待执行**。
10. **文档族未随 v21 收敛**：04-变更记录.md 末行为 v6.5（无 v21 接管行）；FM-001 功能全景矩阵为 v20 全案口径（含 DSH/Magpie/Tailscale 行）；RK-001 为 v1.9 旧风险集（R4 auth-gate「待验证」与 v21 无会话门口径冲突）；00-方案书 §4「bats 三套」与实况单文件不一致——文档刷新**待执行**。
11. **任务简报口径差异备案**：简报「tests/ 全集 119 用例」（§9.1 无出处）、「G 清单整改=T-19 域」（§10.2 实况 T-18）、「面板 8000」（§4.3 v21 为 8443）、「init --from-backup」（§7.3 实况 --backup-repo）、「95-config-sync 段」（§4.3 不存在）——本文均按实况撰写并备案，供需求方复核（**待确认**）。

## 附录 A 勘查取证清单（file:line 索引）

| 主题 | 证据点 |
|---|---|
| 定位/口径 | `README.md:1-3,15-16,22,32`；`docs/00-v21方案书.md:9-33`（D1~D6/架构/验收）；方案 `AGENTS.md` 口径①~⑥ |
| 分层构建 | `layered/config/layers.yaml:3,11-18`；`layered/config/registry.yaml:4,17-22`；`scripts/build.sh:17-36`；`layered/README.md`（漂移对照） |
| 配置源/渲染 | `config/config.example.yaml:6-35`；`entrypoint.d/20-render.sh:6-39`；`entrypoint.d/04-config.sh:31-56` |
| 启动链 | `entrypoint.sh:54-63,68-71`；`10-base.sh:9,118-120,133-137,155-268`；`05-vpn.sh:17-18,42-59`；`08-source-policy.sh`；`30-filebrowser.sh:88-89,108,147-154`；`40-homepage.sh`；`80-services.sh:8-38`；`90-verify.sh`；`90-smoke.sh` |
| 服务面路由 | `config/vpn/Caddyfile:11-61` |
| v21 工具族 | `tools/v21/init:4-9,39-49,61-131`；`tools/v21/config-fetch:10-27`；`tools/v21/config-push:9-27`；`tools/v21/verify:20-80` |
| vpn-sub | `tools/runtime/vpn-sub.sh:22-47,56-70,74-88`；`tools/runtime/gen-homepage-yaml.sh:15-57`；`tools/runtime/gen-services-md.sh:1-30` |
| 部署面 | `docker-compose.yml:8-10,14-27`；`deploy/oneclick.sh:4-13,61-71,99`；`deploy-kit/Dockerfile`；`deploy-kit/installer/install.sh:9,26-30,80-139,152`；`deploy-up.sh:3-8,24-33,48-73` |
| sidecar/编排 | `solutions/devbox-ts/docker-compose.yml:6-8,18`；`develop/devbox/local/compose.local.yml:5-22` |
| CI | `.github/workflows/devbox-ssh-build.yml:21-23,33-50,52-92,96-150` |
| 测试 | `tests/run-tests.sh:3-4`；`tests/v21.bats`（4 例）；`docs/BTS-001-测试矩阵.md:3-27`（历史 14/111）；git `af5434a` tests 收敛 diff（−1191/+31） |
| 验收 | `docs/人工验收指引.md:1-44`；`docs/REAL-HOST-213.md:1-25`；`docs/archive/`（v20 三件） |
| 库/收敛 | `lib/backup-lib.sh:3-8`（bk_* 7 函数）；docs/13.1:13,45,51-53,101-102,110；docs/14:65,69,75,86,99-113 |
| 还原 | docs/15:17,41,89,244,274-277 |
| key 登记 | docs/19:56,125-134,160,176,316 |
| 生产链/事故源 | docs/18:41,63-64,89,93,100,105,157 |
| 整改域 | docs/16 §4.4/§5.5/§7.5/§8.3/§10；`docs/tasks/README.md` T-18/T-19 行 |

---

## 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：REQ-003 devbox-ssh 方案独立设计文档；定位/边界/架构/关系/部署/接口/测试/序号映射/工程遗留问题全章按仓库 2026-12-14 实况勘查撰写（附录 A 取证清单）；REQ-005 按「独立方案+附加组件编排+渲染归属归位」拍板仅写接口引用；任务简报与实况口径差异（119 用例/T-19 域/端口 8000/init 旗标/95 段）逐项备案于 §11.6-11 |
