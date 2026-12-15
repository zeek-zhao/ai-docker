# REQ-003 · devbox-ssh 方案独立设计文档

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

> **版本**：v1.2 · **日期**：2026-12-14 · **作者**：zeek.zhao · **状态**：v1.2（v1.1 按需求方拍板的文档拆分规范重构为六要素章制，工程遗留问题全量迁出至 `docs/GAP-REQ-003-devbox-ssh-差距与待办.md`；v1.2 新增「10 规范符合性」章，对齐 docs/规范/20-解决方案统一设计规范.md）
> **全局需求序号**：REQ-003（序号映射见 §4.5）· **方案目录**：`solutions/devbox-ssh/`
> **取证口径**：关键论断附 `file:line`（索引见附录 A）；未实况勘查到的信息标注「待勘查」，未执行事项标注「待执行」，未获需求方确认事项标注「待确认」。
> **勘查基准**：2026-12-14 仓库实况（含当日已落盘的 `solutions/devbox-ssh/tools/v21/restore.sh` 与 `solutions/devbox-ssh/tests/restore.bats`，后者尚有 6 例待在役验证，见 §7）。

---

## 1 范围

本文档是 devbox-ssh 方案（REQ-003）的独立设计文档，按需求方拍板的六要素章制组织：**原始需求（§4）、实现方式（§5）、架构设计（§6）、测试方法（§7）、部署方式（§8）、备份方式（§9）**。方案定位为 devbox 系基座镜像 + 部署编排面（v19 拆分 IMG-LAYER-002；v21 目录接管 IMG-V21，commit af5434a）。

方案目录全景：`Dockerfile.app`、`docker-compose.yml`、`deploy-up.sh`、`deploy/`（oneclick 等）、`deploy-kit/`（套件分发镜像）、`layered/`（分层声明）、`config/`（配置唯一来源）、`entrypoint.sh` + `entrypoint.d/`（10 段启动链）、`lib/`（backup-lib / config-lib 内嵌副本）、`tools/`（v21 工具族 + runtime + ops）、`scripts/`（构建入口）、`tests/`（测试入口）、`docs/`（方案文档族）、`README.md`。

**不在本方案范围**：REQ-001（mcp-gw）、REQ-002（magpie-gw）、REQ-004（devbox-dsh）、REQ-005（devbox-ts）的内部设计；共性规范 docs/13.1（备份与快照库）、docs/15（一键还原）、docs/16（方案设计规范）、docs/18（devbox-stack 移除）等只作引用，不在本文复述。工程遗留问题与差距登记见 §11 及 `docs/GAP-REQ-003-devbox-ssh-差距与待办.md`。

## 2 规范性引用文件

| 引用文件 | 引用内容 |
|---|---|
| 根 `AGENTS.md` | §3.5 诚实性（未执行不得断言）、§3.6 配置单一来源（凭证唯一事实源） |
| `solutions/devbox-ssh/AGENTS.md` | 方案级口径：单一配置源、纯化边界、最小暴露、verify 与 bats 共享断言 |
| `solutions/devbox-ssh/docs/00-v21方案书.md` | v21 拍板项 D1~D6（镜像纯化、端口 8443、TS 旁挂等） |
| `docs/GAP-REQ-003-devbox-ssh-差距与待办.md` | 本方案设计要求与仓库现状的差距总表、遗留问题登记、弥补路线 |
| `docs/规范/13.1-备份与快照库.md` | bk_* 函数契约、双库捆绑、分叉明细与下沉清单（BK-1/BK-2） |
| `docs/规范/14-重复代码清理方案.md` | D2/D3 副本收敛、D5 游离配置处置、部署壳模板化顺序 |
| `docs/规范/15-通用一键还原设计规范.md` | 还原等级模型 L1~L4、restore 统一契约、锁与回滚判据 |
| `docs/规范/16-方案设计规范.md` | G 表整改登记（G-01/G-02/G-03/G-22/G-24 等） |
| `docs/规范/18-devbox-stack移除设计方案.md` | 生产部署链归属、wait-digest 名址差（C-303） |
| `docs/规范/19-Key统一管理规范.md` | 方案内密钥登记行 11/14/15/16~20/GIT_PUSH_CRED/CONFIG_REPO 三元组 |
| `solutions/devbox-ssh/docs/BTS-001-测试矩阵.md` | 历史测试基线（v4.0，111 例，已随 af5434a 退役） |
| `solutions/devbox-ssh/docs/人工验收指引.md` | 人工验收册基线（§7.4 引用） |
| `.github/workflows/devbox-ssh-build.yml` | CI validate/build/deploy-kit 三 job 门禁 |
| `docs/REQ-004-devbox-dsh-设计文档.md`、`docs/需求/REQ-005-devbox-ts-设计文档.md` | 下游依赖与附加组件接口 |

## 3 术语和定义

| 术语 | 定义 |
|---|---|
| 基座 | devbox 系镜像栈的最底层方案（devbox-ssh），devbox-dsh、devbox-ts 以其为基底或宿主 |
| 单一配置源 | 容器内 `/etc/devbox/config.yaml`，渲染清单经 check→apply 两段式生效的唯一事实源 |
| 纯化边界 | v21 拍板：devbox-ssh 不含 Magpie/DSH/Tailscale 任何实现与渲染产物 |
| 最小暴露 | v21 拍板：对外仅 web 端口（默认 8443）+ 可选 SSH 发布，无 9999/3425 等旧口 |
| verify 分服务自检 | `tools/v21/verify` 按 caddy/direct/filebrowser/homepage/terminal/ssh/vpn 分服务出 PASS/FAIL/SKIP |
| 内容寻址分层 | common/layered-image-build 引擎按 layers.yaml 声明构建，上游 digest 锁定 |
| deploy-kit | deploy-kit/Dockerfile 构建的套件分发镜像，容器内自动执行安装流程 |
| vpn-sub | 订阅产物生成器（vless.txt/clash.yaml/singbox.json） |

## 4 原始需求

### 4.1 用户口径（照录）

> 「本机单体开发环境，软件较为全面，可通过浏览器访问其文件系统，并使用其 VPN 等能力。」

### 4.2 能力分解与归属

| 用户能力 | 方案内实现归属 |
|---|---|
| 单体开发环境 | 分层镜像（toolchain/base 冻结层复用 + app 层）+ dev 用户（uid/gid 对齐宿主）+ zsh/tmux/sudo（10-base.sh:118-137） |
| 软件较为全面 | toolchain/base 冻结层承载全量软件（base digest `sha256:0f460c97…cb5fa`，layers.yaml:18，v20 冻结 2026-12-12） |
| 浏览器访问文件系统 | FileBrowser 双视图：数据视图 `/file-share`（8081，读写）+ 系统视图 `/sys-share`（8082，只读快照） |
| VPN 等能力 | Xray VLESS-WS 主 10001 / XHTTP 回退 10000 + vpn-sub 订阅产物（§6.4） |
| （隐含）统一入口 | Caddy 单端口门面 + HomePage 导航 + ttyd Web 终端 + sshd |

### 4.3 边界界定

- **端口口径**：web 入口默认 8443（拍板 D4，避让 8000——8000 被 magpie-gw 占用）；简报口径「面板 8000」系 v20 旧栈历史口径，与本方案实况不符（差异备案见 GAP）。
- **纯化边界**：本方案零 Magpie/DSH/Tailscale 实现；v20 遗留渲染段（deploy-up.sh 等）属待清理项，登记于 GAP。
- **SSH 发布**：默认不发布宿主端口（`${SSH_PUBLISH:-}` 为空时 compose 不映射 22），部署方按需 `--ssh-publish`（D2 建议 2222）。

### 4.4 对 REQ-005（devbox-ts）的接口引用口径

需求方拍板（docs/17 §7.4 记录）：「独立方案 + 附加组件编排 + 渲染归属归位」——devbox-ssh 不实现 Tailscale；`features.tailscale` 开关与 TS 渲染函数归属 REQ-005。现状 `config/manifest.yaml:65-86` 与 `config/values.default.yaml:27-32` 仍残留 TS 渲染目标，待随 REQ-005 归位处置（**待确认**，登记 GAP）。

### 4.5 全局需求序号映射

| 序号 | 方案 | 与本方案关系 |
|---|---|---|
| REQ-001 | mcp-gw | 无直接依赖 |
| REQ-002 | magpie-gw | 8000 端口占用方（D4 避让依据） |
| **REQ-003** | **devbox-ssh** | 本文 |
| REQ-004 | devbox-dsh | 下游：FROM devbox-ssh:ssh，digest 固定 |
| REQ-005 | devbox-ts | 附加组件：network_mode 容器复用本方案网络栈 |

## 5 实现方式

### 5.1 唯一配置源与渲染链

配置五段结构（`config/config.example.yaml`，行号为样例锚点）：

| 段 | 样例行 | 内容 |
|---|---|---|
| identity | :6 | hostname/name |
| network | :9-15 | web_port 默认 8443；ssh_bind 默认空（不发布）；hosts（LAN IP 列表）；tls 默认 self-signed |
| auth | :17-23 | portal_password；users：dev/root（dev 配 ssh_pubkey 后自动关闭密码登录） |
| services | :24-32 | filebrowser/homepage/terminal/portal_auth/vpn（enabled/uuid/sharecode） |
| backup | :33-36 | repo `<owner>/devbox-backup`、branch main、path `devbox-ssh/config.yaml` |

渲染链：`entrypoint.d/20-render.sh:6-39` 以 `config/manifest.yaml` + `config/values.default.yaml` 驱动 render-config（Go 实现，`scripts/render-config/main.go`）执行 **check→apply** 两段式；`WB_STRICT_RENDER=1` 时失败即退出。派生层 `entrypoint.d/04-config.sh:31-56` 由配置导出 WEB_PORT、SSH_BIND/CADDY_HOSTS/LAN_IP=hosts[0]、各服务开关、VPN_ENABLED/VPN_UUID、备份三元组；缺配置时 `entrypoint.sh:54` 的 load_config 守卫直接报错并提示先执行 init。

### 5.2 启动链

`entrypoint.sh:54-63` 固定顺序：load_config(04) → start_vpn(05) → start_base(10，内含 Caddy) → source_policy(08) → filebrowser(30) → homepage(40) → gen_services(80) → verify(90-verify) → wait(90-smoke)。入口路由 `entrypoint.sh:68-71`：`init` / `config-push` / `config-fetch` 直达 `tools/v21`。

### 5.3 服务面组件实现要点

| 组件 | 实现要点 | 证据 |
|---|---|---|
| Caddy 门面 | `${WEB_PORT}` 单端口；自签证书写 `/var/lib/devbox/tls`，SAN 幂等重签（devbox/localhost/127.0.0.1/LAN_IP/hosts） | 10-base.sh:155-268 |
| ttyd | 127.0.0.1:7681，`-b /term`，dev 身份，tmux + zsh | 10-base.sh:133-137 |
| sshd | :22；PasswordAuthentication yes / PermitRootLogin no；dev、root 均 sudo NOPASSWD | 10-base.sh:118-120 |
| FileBrowser 数据视图 | 8081 `-b /file-share`；FB_ROOT=/home/dev/files；workbuddy profile 下 ro 挂载 + Disallow 隐藏（DL-009） | 30-filebrowser.sh:108,147-154 |
| FileBrowser 系统视图 | 8082 `-b /sys-share` 只读；SYS_VIEW=/export/system 经 mount --bind remount ro，失败回落 cp -a 快照；独立 DB 与口令 | 30-filebrowser.sh:88-89 |
| HomePage | 3000，守护循环自愈 | 40-homepage.sh |
| Xray | 10000 XHTTP / 10001 WS；config.json 渲染后 `-test` 再启动；状态写 status.json | 05-vpn.sh:17-18,42-59 |
| 源策略 | 08-source-policy.sh 探测 npmmirror/GitHub 可达性 → source-policy.env（600）+ .public（644），upsert npmrc/bunfig | 08-source-policy.sh |
| 凭据视图 | gen-services-md.sh → /run/devbox/SERVICES.md（唯一凭据视图）+ gen-homepage-yaml.sh | 80-services |
| 冒烟 | 90-smoke 探测 3000/8081/8082 后 wait CADDY_PID | 90-smoke |

### 5.4 工具族

- `tools/v21/`：init、config-fetch、config-push、verify、restore（2026-12-14 落盘，§9.6）。
- `tools/runtime/`：gen-services-md、gen-homepage-yaml、vpn-sub.sh、subscription.js（buildVless/buildClash/buildSingbox）、credentials-lib（含 redeploy-clean.sh——其头注释 v6.5 仍指向已退役 solutions/devbox 与 gw-deploy.env，:8-12 未随 v21 适配，登记 GAP）、gen-mounts-doc。
- `tools/ops/`：env-check（v20 旧键口径，登记 GAP）、deps-drift、update-base-image。
- `lib/`：backup-lib.sh（bk_* 内嵌副本，docs/14 D2；v21-M6 git 链路增强）、config-lib.sh（旧版副本，缺 v20-P4.2k 修复，docs/14:69 D3）。

## 6 架构设计

### 6.1 分层镜像构建链

`layered/config/layers.yaml`：image `devbox`、chain `[app]`（:11-12）；app 层 dockerfile `Dockerfile.app`、from_arg `BASE_LAYER_TAG`（:15-16）；base 层 digest `ghcr.io/<owner>/devbox@sha256:0f460c97…cb5fa`（:18）。构建入口 `scripts/build.sh:17-36`：CA 注入（layered/context/ca）→ render-config 编译 → 委托 `common/layered-image-build/scripts/build-layer.sh devbox-ssh <LAYER>`。镜像名现状三形态并存（layers.yaml `devbox` / workflow `devbox-ssh` / README+oneclick `devbox:v21`），属 G-24 族缺口，统一方案待拍板（GAP）。

### 6.2 服务面拓扑与端口路由

Caddy 路由（Caddyfile:11-61）：`/vws`→10001、`/vless`→10000（仅 auto 模式）、`/term/`→7681（308）、`/file-share/`→8081、`/sys-share/`→8082、`/`→3000 兜底（lb_try_duration 2s，超时 503），其余 404；`tls.mode none` 可关 HTTPS。调用矩阵：浏览器→Caddy 8443（HTTPS 自签，无统一会话门，各服务自带登录）；VPN 客户端→:8443/vws、/vless；SSH 客户端→`${SSH_PUBLISH:-}:22`；init/push/fetch→GitHub（GH_TOKEN 链 + GIT_PUSH_CRED 推链）。

### 6.3 方案间关系

| 关联方案 | 关系 | 证据 |
|---|---|---|
| devbox-dsh | 下游镜像 FROM devbox-ssh:ssh，digest 固定；build paths 监听 solutions/devbox-ssh/** | 根 AGENTS §2.1 |
| devbox-ts | sidecar compose `network_mode: container:${UPSTREAM_CONTAINER:-devbox-ssh}` 不发布端口；生产两容器编排见 develop/devbox/local/compose.local.yml:9-22 | devbox-ts/docker-compose.yml:6-8,18 |
| magpie-gw | 8000 占用方，D4 避让依据；gw 下线后 oneclick web-port 可改 8000 | oneclick.sh:7 |
| mcp-gw | backup-lib 同源分叉关系（docs/13.1 附录 A） | lib/backup-lib.sh |

### 6.4 vpn-sub 接口

产物 `/run/devbox/vpn-sub/{vless.txt,clash.yaml,singbox.json}`（权限 600）；调用点：05-vpn.sh:55-56 与 80-services 双点幂等（`vpn-sub.sh --port $WEB_PORT --tls 0`）。凭证兜底链：status.json → `/var/lib/devbox/vless-uuid` 持久化 → values vpn.uuid，全部缺失拒绝生成（vpn-sub.sh:44-47）；W7：alipay 节点去重 + singbox 补 7 节点差集（:56-70）；N4：sharecode 为空不拼 query（:60-62）。

### 6.5 已知路由缺口（登记 GAP）

HomePage VPN 卡片 `gen-homepage-yaml.sh:44-48` href 指向 `${BASE}/vpn-sub/`，但 Caddyfile:11-61 无该路由 → 浏览器点击 404（订阅产物实际经容器内文件交付）。弥补动作见 GAP。

## 7 测试方法

### 7.1 测试资产全集（2026-12-14 实况）

| 资产 | 内容 | 状态 |
|---|---|---|
| `tests/run-tests.sh` | 入口：`exec bats .`（:3-4） | 在役 |
| `tests/v21.bats` | 4 例：v21-config（/etc/devbox/config.yaml yq 关键字段，CI 静态 skip）/ v21-caddy（caddy validate + tls 路径 grep）/ v21-verify（verify.log FAIL=0）/ v21-entrypoint（bash -n 入口与分段） | 在役 |
| `tests/restore.bats` | 14 例 = **8 活 + 6 skip（待在役验证）**：dry-run 零变更（sha256 不变）、非法等级→1、非交互 L3 未 --yes→64、--config backup 全落空→2、并发锁→6、--json restore-report/1 校验、幂等 dry-run、L4 未配 CONFIG_REPO 告警且 exit 0；skip 面含 L1/L2/L3 卷语义、回滚 4/5、幂等真实 no-op、L4 生产宿主全流程 | 部分在役（文件在工作区有未提交改动，状态以仓库收口为准） |
| `tests/fixtures/restore-json-check.py` | --json schema 离线校验（187B） | 未跟踪（待随仓库收口） |
| `docs/BTS-001-测试矩阵.md` | 历史基线 v4.0：14 文件/111 例（smoke26/sshd4/ttyd3/caddy5/fb6/homepage5/xray5/mounts5/entry-matrix15/san4/policy11/base-image9/layer-config4/vpn9） | 已随 af5434a 退役（历史参照） |

历史口径备案：简报所称「tests/ 全集 119 用例」在仓库实况与既有文档中均无出处（**待确认**，登记 GAP）。

### 7.2 运行方式与 CI 门禁

- 本地/容器内：`bash tests/run-tests.sh`（bats 全目录）；CI 静态环境以 skip 标注。
- CI validate（devbox-ssh-build.yml:34-44）：全量 `bash -n`（*.sh、entrypoint.d/*.sh、tools/v21/*、lib/*.sh）→ `bats -c tests/v21.bats` 计数 ≥3 → `docker compose config --quiet`（:45-49，WEB_PORT=8443）。
- **缺口**：CI 计数门仅覆盖 v21.bats，restore.bats 未纳入计数（登记 GAP）。

### 7.3 分服务自检基线

`tools/v21/verify [caddy|direct|filebrowser|homepage|terminal|ssh|vpn|all]`：入口直达 200、host#n 逐项、filebrowser JWT、homepage 两层结构+href 非 127.0.0.1、ttyd 200、sshd banner、vpn 进程+10000 探测（未启用 SKIP）；`all` 任一 FAIL 即 exit 1（verify:20-80）。启动链末段 90-verify 将结果写 `/run/devbox/verify.log`（FAIL 不阻断启动，由 healthcheck 兜底）。人工验收基线：`PASS=9 FAIL=0`（vpn 未启用时 SKIP）。

### 7.4 验收册基线

- **人工验收册** `docs/人工验收指引.md`：oneclick 方式 A（local）/方式 B（backup）部署；8 项验收表（:22-29）——面板登录门 8443、凭证登录、FileBrowser 上传下载往返、Web 终端、SSH、verify 自检、配置回环（config-push 后改字段再 config-fetch 内容一致）、端口收敛（无 9999/3425 旧口）；回滚 = compose down + 旧栈 v20 镜像重建（:34-36）。
- 真机事实 `docs/REAL-HOST-213.md`：213 内网宿主、构建用 setsid nohup、宿主 bats 可用、出海链路不稳须国内镜像。
- 历史参照：docs/archive v20 验收三件（退役）。

### 7.5 在役必测面（待执行）

restore.bats 的 6 例 skip 待在役环境验证；docs/15 §4.10 规定的必测面 8 类（dry-run 零变更、L1/L2/L3 卷语义、来源链降级全落空→2、校验失败拒绝落位、verify 失败回滚 4/回滚失败 5、并发锁与陈旧锁、--json 一致性、幂等 no-op）以 restore.bats 为落点补全；docs/15 §4.9 适配矩阵 devbox-ssh 行待回填。归属 T-16，见 GAP。

## 8 部署方式

### 8.1 镜像产物与 CI 通道

ghcr.io/<owner>/devbox-ssh:{latest, <yyyyMMdd>, dev-<分支>}（workflow:74-79 tag 矩阵）+ devbox-ssh-kit 同矩阵（workflow:22 + deploy-kit job：kit 构建 + `bash /kit/common/deploy/smoke.sh /kit` 冒烟 + GC 挂 weekly patrol :96-150）；本地构建 `LAYER=all bash scripts/build.sh`；引擎回调门禁 layered/verify.sh。

### 8.2 部署入口

| 入口 | 形态 | 要点 |
|---|---|---|
| `deploy/oneclick.sh` | 宿主一键脚本 | --mode local|backup、--web-port（默认 8443）、--ssh-publish、--stop-old（清 devbox/devbox-ts/devbox-magpie 旧栈 :47）；生成配置→compose `-p devbox-ssh` up -d --force-recreate（:70-71）→等 healthy（60×2s）→容器内 verify（:85）→宿主冒烟 /login（:89）→打印访问清单与打码凭证（:94-99） |
| `deploy-kit/` | 套件分发镜像 | docker run devbox-ssh-kit 自动 installer/install.sh：模式选择→init（--set 预置）→产物落 /work/devbox-data/→compose 拉起→verify all（:9,80-139）；安装时备份现有配置为 config.<短名>.<YYYYMMDD-HHMMSS>.yaml（:26） |
| `deploy-up.sh` | 生产部署壳 | STATE（本地凭据汇总文件，不入库）+ config/mirrors.lock.json 锁 digest 渲染 env→docker compose -p devbox（:6-8,:58-65,:69）；含 v20 遗留渲染段与 ts serve 钩子（清理登记 GAP）；deploy-up.sh state+mirrors.lock 构成 docs/15 所指 L4 雏形 |
| `docker-compose.yml` | 单容器编排 | image `${DEVBOX_IMAGE:-ghcr.io/<owner>/devbox-ssh:latest}` pull_policy always（:8-9）；仅 8443 + 可选 SSH_PUBLISH:22（:21-22）；CONFIG_FILE 单文件 ro 挂载（:24）；healthcheck /login 200/302（:26-30）；CONFIG_FROM_BACKUP=repo 时启动前先拉取配置（:18） |

生产部署链归属拍板（docs/18）：develop/devbox/local/ 仓库级两容器编排面 + deploy-up.sh；kit 仅分发形态、生产不经 kit。三入口并存的收敛属 G-02（GAP）。

### 8.3 config.yaml 渲染与 init 两模式

`tools/v21/init`（133 行）双模式：

- **备份仓模式**：`--backup-repo` / `--backup-branch`（默认 main）/ `--backup-path`（默认 `devbox-ssh/config.yaml`，:65-66）；repo/path 缺失即 exit 1（:67）；拉取经 config-fetch 落 `/etc/devbox/config.yaml`（:70-72）。
- **本地模式**：`--local --out <file>`；gen_pw 随机生成逐项确认（:16,77-78）；VPN UUID 自动（:79）；hosts 默认取本机源地址（:80）；web_port 默认 8443 非数字回退（:82-83）；ssh_bind 空不发布；生成 YAML 600（:122）后可选 config-push 推送备份仓（:125-131，失败 exit 4）。
- 退出码：0 完成 / 1 中止缺参 / 2 网络 / 3 校验 / 4 一致性 / 64（非交互环境）。通用旗标 `--set k=v` / `--yes`。
- 口径备案：简报所写「init --from-backup」旗标在实况中不存在，实况为 `--backup-repo` 旗标族 + compose `CONFIG_FROM_BACKUP=repo` 语义（登记 GAP 待确认）。

### 8.4 生产编排面

develop/devbox/local/（仓库级，非本方案目录）：v20 D2 起两容器 ts+devbox 编排（compose.local.yml:9-22），Magpie 由 magpie-gw 栈承担；部署壳模板化薄壳化顺序 mcp-gw→devbox-ssh→magpie-gw（docs/14 §8，待执行，T-13）。

## 9 备份方式（规范节）

### 9.1 备份对象与备份仓链

本方案唯一需要备份的实体是**单一配置源**：容器内 `/etc/devbox/config.yaml` ⇄ 备份仓 `github.com/<owner>/devbox-backup`（branch `main`，path `devbox-ssh/config.yaml`；config.example.yaml:33-36；docs/19:176）。三元组（repo/branch/path）固定于方案唯一来源，不得散落硬编码（docs/13.1 §6.2 口径）。除配置外，本方案 compose 无命名卷/数据卷（docker-compose.yml:24 仅 CONFIG_FILE 单文件 ro），故无额外数据备份面。

### 9.2 备份工具契约

| 工具 | 契约 | 证据 |
|---|---|---|
| `config-push` | 推送本地配置至备份仓 → 回读 → sha256 双向比对，一致打印 sha+commit，不一致 exit 4；缺参 exit 1 | tools/v21/config-push:4-6,16-27 |
| `config-fetch` | 拉取备份仓配置落 `/etc/devbox/config.yaml`（600）；缺 repo/path exit 1、下载失败 exit 2、yq 校验（.identity + has("network")）失败 exit 3 | tools/v21/config-fetch:4-7,18-27 |
| `lib/backup-lib.sh` | bk_* 内嵌副本（docs/13.1 分叉明细）：bk_token_resolve 五源链（GH_TOKEN→GITHUB_TOKEN→cfg deploy.gh_token→gw-deploy.env→backup.token 文件）；bk_download_file v21-M6 git 链路（213 出站代理对 api.github.com 写路径 404，git 读免凭证；容器内读私有仓须 GIT_PUSH_CRED）；bk_push_file 先落本地快照 `/var/lib/devbox/backup-snapshot/`（:66），推送失败输出 local-snapshot 且 return 0 不阻塞部署；提交身份 devbox-v21@local 固定 | lib/backup-lib.sh:14-22,46-89 |

分叉和解（BK-1/BK-2 下沉、副本-2 收敛）随 docs/13.1 §8 与 docs/14 D2/D3 处理，git 通道是否上游化**待确认**（GAP）。

### 9.3 备份时机与策略

1. init 本地模式生成配置后**可选** config-push 推送备份仓（init:125-131）。
2. 配置任何变更经渲染链落 `/etc/devbox/config.yaml` 后走 config-push（哈希比对防漂移）。
3. compose `CONFIG_FROM_BACKUP=repo` 时启动前先 config-fetch 拉取（docker-compose.yml:14-18）——以备份仓为部署输入的口径。
4. kit 安装时对现有配置先备份为 `config.<短名>.<YYYYMMDD-HHMMSS>.yaml`（installer/install.sh:26）。
5. bk_push_file 每次推送前先落本地快照 `/var/lib/devbox/backup-snapshot/<repo_path>`（backup-lib.sh:66），作为推送失败的本地兜底。

### 9.4 数据卷与持久化清单

| 层 | 点位 | 性质 |
|---|---|---|
| 宿主挂载 | CONFIG_FILE 单文件 ro（docker-compose.yml:24） | 唯一持久配置 |
| 容器持久态 | /var/lib/devbox/tls（自签证书对，幂等重签 10-base.sh:155-268）；/var/lib/devbox/vless-uuid（uuid 兜底持久化，正源为 config.vpn.uuid）；/var/lib/devbox/backup-snapshot/（推送本地快照） | 可再生物，重建即失、可再生 |
| 运行态 | /run/devbox/{SERVICES.md, verify.log, xray/status.json, caddy-hosts, vpn-sub/} | 非持久，每次启动再生 |
| 复原语义 | L3 down -v 删除卷后重建不丢业务数据（本方案无数据卷）；还原判据、锁与回滚见 §9.6 | — |

### 9.5 快照文件与游离件

仓库根存在游离快照 `devbox-ssh-v21/config.yaml`（861B，2026-12-13，含真实凭证，本文明细分述——真实密钥零出现）。处置口径（docs/14 §6.1、D5；T-01）：先经 config-push 推送 + config-fetch 回读 sha256 双向比对确认备份链覆盖一致，然后 `git rm -r devbox-ssh-v21/` 并随删空目录，证据记 docs/14 修订历史。**待执行**（GAP）。

### 9.6 还原流程（restore.sh L1~L4）

`tools/v21/restore.sh`（689 行，2026-12-14 落盘；实现 docs/15 §4 统一契约）：

| 等级 | 语义 | 数据卷/配置处置 |
|---|---|---|
| L1 | compose restart | 不动配置，快速恢复 |
| L2（默认） | up -d --force-recreate（保卷） | 配置来源链生效 |
| L3 | down --remove-orphans --volumes + up | 全删重建；破坏性确认（--yes 或 TTY，否则 64） |
| L4 | init --backup-repo 全新渲染 + down -v + up | 迁移级 fresh；无回滚语义 |

- 配置来源链（pick_config，restore.sh:454-501）：显式 `--config backup|fresh|<file>` > 自动链（本地现配置 → 备份仓 config-fetch）→ fresh 不参与自动链；全落空 exit 2。宿主配置解析链：$DEVBOX_CONFIG_HOST → deploy/generated/config.yaml → devbox-data/config.yaml → .env CONFIG_FILE → /etc/devbox/config.yaml（kit 只读形态）。
- 前置检查：部署面完整性、备份仓可达、pre-restore 配置备份（out/pre-restore-<ts>.yaml，失败中止）、磁盘水位（默认 20GB 阈值，禁硬编码散落）、破坏性确认、before 状态记录（容器/卷清单，label com.docker.compose.project=devbox-ssh）。
- 判据与回滚：verify all 全绿为唯一成功判据（PASS>0 且 FAIL=0）；失败按 ROLLBACK_CMDS 还原 pre-restore 配置并复验→exit 4（回滚成功）/5（回滚失败）；幂等门：配置 sha 未变且 verify 全绿→no-op 0。
- 锁：`${RESTORE_LOCK:-/run/devbox/restore.lock}` flock + JSON 锁内容，陈旧锁接管（docs/15 §4.7 统一路径）。
- `--json` 输出 restore-report/1 结构（restore.sh:110-172）；`--dry-run` 永不变更。
- 退出码：0/1/2/3/4/5/6（锁冲突）/64（非交互未 --yes）/130（中止）。

### 9.7 与 docs/15 一键还原规范的衔接

- docs/15 §4.9 适配矩阵 devbox-ssh 行仍标「L1/L2/L3 无、restore.sh 待补、锁与执行宿主待勘查」——restore.sh 已落盘实现 L1~L4，**规范行待回填**（待执行，GAP）。
- docs/15 §4.10 必测面 8 类已部分落在 restore.bats（8 活例），6 例在役验证待执行（§7.5）。
- 人工验收册第 7 项「配置回环」（config-push → 改字段 → config-fetch 内容一致）即备份链最小验收面。

## 10 规范符合性

本章依据 `docs/规范/20-解决方案统一设计规范.md` v1.0 §5「符合性检查单」（六域 37 项）对本方案逐项判定，判定日期 2026-12-14。判定口径：**符合**＝查得实现证据（`file:line`）；**差距**＝现状与条款冲突（引 `docs/GAP-REQ-003-devbox-ssh-差距与待办.md` 编号）；**待整改**＝无法判定或依赖未拍板事项（挂最近任务号或标注待评估）。真实密钥零出现，凭证仅以 docs/19 登记名指代。

### 10.1 镜像命名与 tag 通道

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 镜像名＝方案 ID（devbox-ssh） | 差距 | 三形态并存 devbox/workflow devbox-ssh/kit devbox-ssh-kit（`layered/config/layers.yaml:11`；`devbox-ssh-build.yml:21`）→ GAP-04 |
| kit 镜像＝<方案名>-kit | 符合 | KIT_IMAGE=devbox-ssh-kit（`devbox-ssh-build.yml:22`） |
| 业务 tag 走 stable / stable-<yyyymmdd> 通道，禁 latest/时间戳/分支名 tag | 差距 | latest 主通道未停发＋PR dev-<编号>-merge＋快照 YYYYMMDD（`devbox-ssh-build.yml:73-85`；`registry:100-109,15-16`）→ GAP-20（本版新增） |
| PR 构建不推正式 tag | 符合 | PR 仅推 dev-<编号>-merge 预发 tag、不推正式 tag（该 dev tag 自身收敛记 GAP-20） |
| 推送在测试之后（先测后推） | 差距 | 镜像内 bats 于 push 后执行（`devbox-ssh-build.yml:84-88`）→ GAP-22（本版新增） |
| GC 已挂接且参数与 registry 登记一致 | 差距 | kit GC 仅注释挂 weekly patrol（patrol 不存在，`devbox-ssh-build.yml:134-136`；`registry:119,139`）→ GAP-21（本版新增） |

### 10.2 一键部署与还原

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 部署面单入口 deploy-up.sh（init→up→verify→backup 四阶段） | 符合 | `deploy/oneclick.sh:70-89` 四阶段＋`deploy-up.sh` |
| init 双模式（--backup-repo / --local） | 符合 | `tools/v21/init:65-131`（--backup-repo/--local 双模式） |
| restore.sh L1~L4 契约（--dry-run/--json/退出码/锁/回滚） | 符合 | `tools/v21/restore.sh` L1~L4 全契约（pick_config `:454-501`、pre-restore、flock、--json、退出码 0/1/2/3/4/5/6/64/130） |
| 配置来源链三层（显式 > 现配置 → 备份仓 → fresh） | 符合 | `restore.sh:454-501`（pick_config 来源链） |
| 备份 path 固定契约（<方案>/config.yaml） | 符合 | `tools/v21/config-push:16-27`（sha256 双向比对 exit 4）＋path 固定 devbox-ssh/config.yaml |
| 方案文档族最小集＋验收闭环 | 差距 | restore 在役验证 6 skip＋docs/15 §4.9 行未回填 → GAP-16（T-16） |

### 10.3 流水线

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 一目录一工作流，文件名 <方案ID>-build.yml | 符合 | `.github/workflows/devbox-ssh-build.yml` |
| 触发白名单（branches 白名单＋paths 过滤） | 符合 | 白名单 main, feat/**＋paths 过滤（`:4-12`） |
| 红不入库（测试先于 push，PR 构建零 registry 写） | 差距 | push 后镜像内 bats＋PR 亦推 tag（`:84-88`）→ GAP-22 |
| 正式通道仅 stable（registry ci_read 三读取点） | 差距 | latest 主通道（`registry:100-109`）→ GAP-20 |
| buildx registry cache（layer-<层名>-<hash12>） | 差距 | 无 buildx cache＋无 bats 报告 artifact（`:81-84,114-127`）→ GAP-23（本版新增） |
| bats 统一入口 tests/run-tests.sh | 差距 | CI 直呼 bats -c tests/v21.bats（`:40-44`）未走统一入口 → GAP-24（本版新增） |
| 构建统一走分层引擎 common/layered-image-build（不复制引擎） | 符合 | `scripts/build.sh:17-36` 薄壳委托 common/layered-image-build，未复制引擎代码 |

### 10.4 基础库

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| tools 三分区 build/ops/runtime | 差距 | 无 build/ 分区（tools/ 现状 v21 工具族＋runtime＋ops）→ GAP-01（T-18） |
| 渲染/校验库唯一来源 common/config-lib.sh＋render-config.py | 差距 | `lib/config-lib.sh` 旧版副本＋自有 Go render-config 并存 → GAP-09（T-12） |
| TS 宿主提取唯一 common/ts/extract-hosts.sh | 符合 | 本方案不涉及 TS 宿主提取（消费方为 REQ-005/REQ-004 域） |
| 公共库引用候选链＋缺库 FATAL | 待整改 | lib/ 内嵌副本直 source，无候选链＋FATAL → T-12 |
| 公共库唯一实现（方案内无副本） | 差距 | `lib/{backup-lib,config-lib}.sh` 双副本分叉 → GAP-09（T-12） |
| 公共库版本化（版本号＋变更记录） | 待整改 | common/ 版本化机制未建 → T-12 |

### 10.5 共享备份

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 统一备份仓 <owner>/backup 单仓分支分目录 | 差距 | 独立仓 owner/devbox-backup 违统一 <owner>/backup 单仓分目录制（`config/config.example.yaml:34`；`docs/19:176`；docs/13.1 §3）→ GAP-25（本版新增） |
| 备份操作统一 bk_* 函数族 | 差距 | v21-M6 git 链路分叉（local-snapshot 失败语义，`lib/backup-lib.sh:63-88`）→ GAP-09 |
| 备份内容校验（哈希/syntax） | 符合 | `tools/v21/config-push:16-27` sha256 双向比对 |
| 恢复定位 bk_pick_latest 单一 | 符合 | path 固定契约（`restore.sh:454-501`＋`config-fetch:18-27`） |
| 双库＝common/＋方案 lib/ 同源同目录 | 符合 | lib/ 与 common/ 同源同目录（副本分叉另记 GAP-09） |
| 备份链文档化并纳入收敛清单 | 差距 | 副本分叉未收敛（docs/13.1 附录 A）→ GAP-09 |

### 10.6 Key 管理

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 密钥登记 docs/19 §5（先登记后部署） | 符合 | `docs/19:125-134` 行 11/14/15/16-20；`docs/19:160`；CONFIG_REPO（`:176`） |
| 密钥注入统一 manifest 渲染器＋credentials-lib/credentials.sh | 符合 | `tools/runtime/credentials-lib.sh`＋`config/manifest.yaml:65-86` 渲染唯一 |
| 仓库零真实密钥（.gitignore 拦截＋占位样例） | 差距 | 游离快照 devbox-ssh-v21/config.yaml（861B）含真实凭证 → GAP-08（T-01） |
| 渲染产物 0600＋密钥零日志纪律 | 符合 | init 生成 600（`tools/v21/init:122`）＋SERVICES.md 600 |
| 运行时注入走 docs/19 §7 通道 | 符合 | docs/19 §7 通道 |
| 轮换流程 docs/19 §8（周期待批示） | 待整改 | 轮换周期待需求方批示（`docs/19:247`）→ GAP-18（T-20） |

### 10.7 小结

37 项判定：**符合 18 ／ 差距 16 ／ 待整改 3**（4.1：2/4/0；4.2：5/1/0；4.3：3/4/0；4.4：1/3/2；4.5：3/3/0；4.6：4/1/1）。本轮新增差距登记 GAP-20~GAP-25（见 `docs/GAP-REQ-003-devbox-ssh-差距与待办.md` §2）。

## 11 工程遗留问题

本方案全部工程遗留问题（docs/16 G 项、docs/14 D 项、docs/18/19 衔接项及 11 项勘查发现的展开与弥补待办）已整体迁出至 `docs/GAP-REQ-003-devbox-ssh-差距与待办.md`，本文不再重复登记。

## 附录 A 勘查取证索引

| 主题 | 证据点（file:line） |
|---|---|
| 分层链 | layered/config/layers.yaml:11-16,18；scripts/build.sh:17-36 |
| 配置五段 | config/config.example.yaml:6,9-15,17-23,24-32,33-36 |
| 渲染链 | entrypoint.d/20-render.sh:6-39；entrypoint.d/04-config.sh:31-56；entrypoint.sh:54,68-71 |
| 启动链 | entrypoint.sh:54-63 |
| 服务面 | entrypoint.d/10-base.sh:9,118-120,133-137,155-268,267；30-filebrowser.sh:88-89,108,147-154；40-homepage.sh；05-vpn.sh:17-18,42-59；80-services |
| Caddy 路由 | entrypoint.d/10-base.sh 内嵌 Caddyfile:11-61 |
| vpn-sub | tools/runtime/vpn-sub.sh:44-47,55-56,56-70,60-62,74-88；05-vpn.sh:55-56 |
| 工具契约 | tools/v21/init:4-9,16,39-49,61-73,75-132；config-fetch:4-7,9,18-27；config-push:4-6,16-27；verify:20-80；restore.sh:6-36,45,53,110-172,244-261,367-385,387-402,443-452,454-501,526-551,565-602,604-628,646,649,660-665 |
| 备份库 | lib/backup-lib.sh:6,11-12,14-22,46-59,61-89,66；docs/13.1 §6-§8、附录 A |
| compose | docker-compose.yml:8-11,14-18,21-22,24,26-30 |
| 部署入口 | deploy/oneclick.sh:7,13,47,52-65,70-71,76-85,89,94-99；deploy-kit/Dockerfile:28；deploy-kit/installer/install.sh:9,26,80-139；deploy-up.sh:6-8,20-21,24-31,48,51-56,58-65,68-84 |
| CI | .github/workflows/devbox-ssh-build.yml:1,16,21,22,33-50,66,68-88,90-92,96-150 |
| 测试 | tests/run-tests.sh:3-4；tests/v21.bats；tests/restore.bats:28-103；tests/fixtures/restore-json-check.py |
| 验收册 | docs/人工验收指引.md:10-13,22-29,34-36,42 |
| 遗留与登记 | docs/GAP-REQ-003-devbox-ssh-差距与待办.md（差距总表）；docs/14:65-69,86,99-102,110-113,174；docs/16；docs/18:63-64,93；docs/19:160,176；docs/tasks/README.md:35,37-38,88 |
| 快照游离件 | 仓库根 devbox-ssh-v21/config.yaml（861B，2026-12-13） |

## 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：按仓库实况勘查产出（随五方案设计文档批次提交） |
| v1.1 | 2026-12-14 | zeek.zhao | 按拍板拆分规范重构为六要素章制（原始需求/实现方式/架构设计/测试方法/部署方式/备份方式）；测试方法补勘查 tests/ 全集（restore.bats 8 活+6 skip）与验收册基线；新增备份方式规范节（备份仓链、工具契约、数据卷清单、快照游离件、restore.sh L1~L4 还原流程与 docs/15 衔接）；工程遗留问题章改为一行引用 GAP；同步修正 §2 中对「docs/01-方案总览」的误引（该名目不存在，改引方案内 00-v21方案书，G-03 登记于 GAP） |
| v1.2 | 2026-12-14 | zeek.zhao | 新增「10 规范符合性」章：依据 docs/规范/20-解决方案统一设计规范.md v1.0 §5 检查单（六域 37 项）逐项取证判定（符合 18/差距 16/待整改 3），新增差距 GAP-20~GAP-25 登记于 GAP 文档；原「工程遗留问题」章顺延为第 11 章；头部版本与 §1.2 章节引用同步更新 |
