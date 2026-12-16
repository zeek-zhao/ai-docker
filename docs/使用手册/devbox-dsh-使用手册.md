# devbox-dsh 使用手册

> ⚠ **真机当前未部署——本手册为首次部署指南**：devbox-dsh 方案截至 2026-12-16 未在真机部署（`docs/部署方案集/部署拓扑与依赖总览.md` 实勘；实装属 v26 重置流程 R6）。文中部署步骤按 `solutions/devbox-dsh/deploy/` 契约编写；标注 `<待实勘>` 的条目（③实装端口/卷名、④跨栈连通）在 T-D4 首次部署时实定后回填。

| 项目 | 内容 |
| --- | --- |
| 文档 | `docs/使用手册/devbox-dsh-使用手册.md` |
| 版本 | v2.4（T-S4 套件镜像形态对齐） |
| 日期 | 2026-12-16 |
| 维护人 | zeek.zhao |
| 读者假设 | 拿不到代码仓库，手里只有 kit 镜像和一台 Linux 宿主（`docs/规范/24-使用手册编写规范.md` 刀口原则） |

> **口径说明（诚实性声明）**
>
> - 本文事实源：`docs/部署方案集/部署拓扑与依赖总览.md`（唯一事实源）、`solutions/devbox-dsh/deploy/{questions.yaml,templates/compose.yml.tmpl,svc.d/dsh.sh}`、`docs/部署方案集/devbox-dsh/{部署方案,测试方案}.md`、`docs/tasks/方案集与完全重置方案-20261216.md`。DSH 版本 **0.2.2-rc.5** 为 ghcr devbox-dsh 历史镜像运行实例实测（`dsh --version` 与 `/opt/devbox/versions.json` 两处一致），非真机现役。
> - 本文按 v26 sidecar 形态（devbox-dsh 主容器 ＋ devbox-dsh-ts tailscale sidecar 共享 netns）修订，替代 v2.1/v2.2 的 v22-GW 网关化口径（「对外入口统一由 devbox-gw 代理、sidecar 挂本容器 netns、问卷 5+2 项」均已作废）。
> - 本文所有凭证一律使用占位符，不含真实密钥；示例中的 `<宿主IP>`、`<hash12>`、`<usage-key>` 等按尖括号占位符约定替换。

---

## 1 你将得到什么

### 1.1 一句话定位

devbox-dsh ＝「**基座 + DSH 组件 + Magpie 上游接线**的应用容器」方案：一条命令跑完问卷后，你得到**两容器共享 netns 形态**——`devbox-dsh`（DSH 应用层主容器：基座服务面 ＋ DSH 面板 ＋ Magpie 上游接线）＋ `devbox-dsh-ts`（tailscale sidecar，持栈发端口；主容器 `network_mode: service:devbox-dsh-ts` 挂其网络命名空间）。对外入口 `https://<宿主IP>:<DEPLOY_DSH_PORT>/`（默认 8000，Caddy TLS 统一入口，由本栈 sidecar 发布，宿主端口 = 容器端口同值映射）。**dsh 服务经 magpie hub 挂接上游 `http://magpie:3425`**——DSH 自身不带模型，模型与 MCP 能力由 magpie-gw 栈提供，**该栈须先行部署**（见 1.4 与部署方案 §2）。

> **真机未部署**：以上为契约目标态；实装按第 2 章执行，属首次部署。

### 1.2 服务清单与端口

唯一必开的宿主端口是 `DEPLOY_DSH_PORT`（默认 **8000**；容器内 Caddy 同端口监听，经 `devbox-dsh-ts` sidecar 发布到宿主与 Tailscale，**宿主/TS 同端口**）。⚠ 8000 归 devbox-gw 方案——两栈并存必须按总览避让规则换端口（如 8010）。SSH 映射 `${DEPLOY_SSH_PORT:-2222}:22` 默认 2222 与 devbox-ssh 方案冲突，**<待实勘>：T-D4 首次部署时按避让规则实定（改值或置 0 关闭映射）**。

| 服务 | 入口路径 | 容器内端口 | 说明 |
| --- | --- | --- | --- |
| 门禁 | `/login` | 9090（auth-gate） | 入口转发认证；主容器 healthcheck 探此处 |
| DSH 面板 | `/dsh/` | 3081 | 主交付物：DeepSeek Harness Web 面板，经 Caddy 反代剥除 `/dsh` 前缀 |
| HomePage 导航 | `/` | 3000 | 服务入口导航页 |
| Web 终端 | `/term` | 7681 | ttyd 终端，Headless 模式入口之一 |
| 文件共享 | `/file-share` | 8081 | filebrowser |
| 系统视图 | `/sys-share` | 8082 | filebrowser（系统侧视图） |
| SSH | 容器 22 | 宿主映射 <待实勘> | `${DEPLOY_SSH_PORT:-2222}:22`；改端口在 `<DEPLOY_DIR>/.env` 设 `DEPLOY_SSH_PORT` 后 `docker compose up -d --force-recreate` |
| Magpie 上游 | 栈外直连 | 3425（magpie-gw 栈内） | **不在本栈**：`/v1` 模型 API ＋ `/mcp/magpie/hub/dsh` MCP hub，经 `DEPLOY_MAGPIE_UPSTREAM` 接线（见 1.4） |

### 1.3 与 devbox-ssh 的关系（镜像分层链）

`ghcr.io/zeek-zhao/devbox-dsh` 镜像按分层链 `devbox-dsh → devbox-ssh:ssh → base / toolchain / core` 构建（下游 FROM 上游 **digest 固定**）：基座提供 Caddy / auth-gate / HomePage / ttyd / filebrowser / sshd 等服务面与工具链，本方案只叠加 DSH 全局安装、档案种子（settings.yaml / cordis.patch.yml / plugin-sources.yaml）、启动钩子与插件清单。对读者而言**一个镜像装齐全部**；分层细节仅在升级/回滚（第 6 章）与镜像排障时需要（见部署方案 §6.1/§7）。

### 1.4 与 magpie 的关系（模型上游，依赖 magpie-gw 栈先行）

DSH 自身不带模型。**前置依赖：magpie-gw 栈已部署且在役**（总览部署顺序第三步挂接上游）。Magpie 上游（经 `DEPLOY_MAGPIE_UPSTREAM` 接线，默认 `http://magpie:3425`）承担三件事：

1. **模型网关**：OpenAI 兼容 `/v1` API，DSH 全部模型请求的上游；
2. **模型清单**：DSH 模型选择器中 provider 名为 **Magpie**，模型 id 形如 `our-free-model/*`（如 `our-free-model/kilo-auto/free`）——`our-free-model/…` 即网关侧真实模型 id，**无 `magpie/` 前缀**（`Magpie ·` 只是 DSH 侧 provider 显示前缀）；
3. **MCP hub**：`/mcp/magpie/hub/dsh`，DSH 会话内可直接调用网关侧 MCP 工具。

> **跨栈连通 <待实勘④>**：默认值 `http://magpie:3425` 为跨 compose 项目名直连，能否跨栈解析与连通待 T-D4 实勘；不可达时参照总览 §6.3 devbox-gw 先例（`docker network connect` 网络挂接）处置或改为可路由地址。已有外部网关时问卷中改 `DEPLOY_MAGPIE_UPSTREAM` 即可（纯 `.env` 配置项，改后 `docker compose up -d --force-recreate` 生效）。

### 1.5 版本与资源要求

| 项目 | 要求 |
| --- | --- |
| 宿主 | Linux + Docker（含 compose 插件）；挂载 `/var/run/docker.sock` 供安装器编排 |
| 前置栈 | **magpie-gw 在役**（强制）；devbox-gw 网关可选（集中路由形态） |
| 端口 | `DEPLOY_DSH_PORT`（默认 8000）未被占用（8000 归 devbox-gw，须避让）；SSH 映射端口 <待实勘> |
| 磁盘 | 预留数 GB（镜像拉取 + DSH 档案播种，播种前有 1.2× 空间预检） |
| 网络 | 可达 ghcr.io（拉镜像）；上游可达（见 1.4）；浏览器可达 `<宿主IP>:<DEPLOY_DSH_PORT>` |
| DSH 版本 | 0.2.2-rc.5（历史镜像实测，随镜像交付，见第 6 章升级口径） |
| 内置插件 | 22 项清单随镜像交付，构建期按 DSH 版本自动匹配兼容版本 |

---

## 2 一键部署

### 2.1 一条命令

五方案共用单一**套件镜像** `ghcr.io/zeek-zhao/deploy-suite:kit`（每方案不再各有部署器镜像，交付形态详见《部署方案集》README §6）。标准调用命令（契约 §1 逐字）：

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work [-v <宿主>/.secrets/ts_token:/run/secrets/ts_token:ro] ghcr.io/zeek-zhao/deploy-suite:kit [--scheme <ID>]
```

本方案即 `--scheme devbox-dsh`（省略 `--scheme` 进入交互选单 `==== 一键部署 · 请选择方案 ====`）：

```bash
# 示例：部署根 ~/my-deploy；TS 形态建议追加 ts_token 只读挂载（两键 TS_AUTHKEY / TS_API_KEY）
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/my-deploy:/work \
  -v /home/jenkins/zeek_work/.secrets/ts_token:/run/secrets/ts_token:ro \
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme devbox-dsh
```

安装器启动行为（契约 §2 行为锚点）：

- **/work 强制挂载**：`<部署根>` 缺失时打印 `未检测到 /work 挂载`（含正确 `-v` 命令）并以非 0 退出。
- **HOST_WORK 三级自动探测（用户零传参）**：env `HOST_WORK` 显式指定 → 部署目录 ancestor 反查 → mountinfo；成功打印 `宿主 WORK=<绝对路径>`，三级全失败打印 `无法定位宿主 WORK` 退出非 0。问卷 `DEPLOY_DIR` 建议答 `/work/devbox-dsh`（宿主侧产物落 `<部署根>/devbox-dsh`；套件自动按宿主 UID/GID 归还产物归属）。
- **端口占用检测**：questions.yaml 全部 `validate:port` 问项（`DEPLOY_DSH_PORT`）渲染前经 `/dev/tcp` 试探＋`ss -tln` 双口径探测宿主侧占用，命中打印 `端口 <N> 已被占用` 并重新提问该项（8000 归 devbox-gw，并存时按 2.2 避让）；确需跳过检测可加 `--force-port`（高级）。
- **ts_token 挂载**（TS 形态建议）：宿主 `/home/jenkins/zeek_work/.secrets/ts_token` 只读挂载为 `/run/secrets/ts_token`；文件不打包入镜像、不入仓；TS_AUTHKEY 可从该文件取值（3.3 口径）。
- **部署完成**：打印 `部署完成` 摘要，产物清单含 `reports/` 行；部署报告自动生成于 `<部署根>/reports/部署报告-<时间戳>.md`（`ins_write_report`，已实装）。

**仓内直跑形态**（已克隆仓库时的等价入口，安装器同源）：

```bash
git clone https://github.com/zeek-zhao/ai-docker.git && cd ai-docker
bash common/deploy/install.sh --scheme devbox-dsh
```

- `-it`：交互式问卷；`--rm`：安装容器退出即清理（安装器不驻留）；
- `-v /var/run/docker.sock:...`：安装器经宿主 Docker daemon 在宿主上编排（部署产物落宿主 `DEPLOY_DIR`，不在安装容器内）；
- `-it`：交互式问卷；`--rm`：安装容器退出即清理（安装器不驻留）；
- `-v /var/run/docker.sock:...`：安装器经宿主 Docker daemon 在宿主上编排（部署产物落宿主 `DEPLOY_DIR`，不在安装容器内）；
- 镜像缺失时自动从 ghcr.io 拉取。

### 2.2 问卷逐项讲解（五问，回车即默认值）

| 问卷项 | 默认值 | 含义 | 修改建议 |
| --- | --- | --- | --- |
| `DEPLOY_DIR` | `~/devbox-dsh` | 部署工作目录（宿主路径）：compose、`.env`、`bin/`、数据落位处 | 部署多套实例时换目录隔离 |
| `DEPLOY_DSH_PORT` | `8000` | Web 页面端口（Caddy；宿主/TS 同端口，sidecar 发布面） | 8000 归 devbox-gw，并存时避让（如 8010）；改动后所有入口路径不变、仅端口变 |
| `DEPLOY_MAGPIE_UPSTREAM` | `http://magpie:3425` | Magpie 上游基址：`/v1` 与 MCP hub 的上游（**依赖 magpie-gw 栈先行**；跨栈连通 <待实勘④>） | 上游不在默认地址时改其可路由地址 |
| `DEPLOY_ENABLE_DSH` | `1` | DSH 面板开关：`1` 启用；`0` 时 `/dsh/` 返回 503「DSH 未启用（compose: ENABLE_DSH=1）」 | 暂不用面板、只要基座服务面时置 0 |
| `DEPLOY_IMAGE_TAG` | `latest` | 应用层镜像 tag：`latest` 滚动最新，或 `dsh-<hash12>` 锁定具体 DSH 版本 | 生产建议锁 `dsh-<hash12>`（见第 6 章） |

> 问卷之外：`DEPLOY_TS_AUTHKEY`（tailscale 鉴权，模板内部变量）与 `DEPLOY_SSH_PORT`（<待实勘>）需就绪。TS_AUTHKEY **可从 ts_token 文件取值**（§2.1 挂载行，文件两键 `TS_AUTHKEY` / `TS_API_KEY`）；问卷未采集时按 3.1/3.3 口径补充。

### 2.3 问卷之后发生什么

问卷确认后，安装器按序执行：渲染 compose 与 `.env`（落 `DEPLOY_DIR`；派生 `services.yaml`，落位 `bin/svc`）→ 拉取 `${DEPLOY_IMAGE}` 与 tailscale sidecar 镜像 → **先起 `devbox-dsh-ts`（healthcheck `tailscale status --peers=false`），healthy 后再起 `devbox-dsh`（自身 healthcheck 探容器内 `127.0.0.1:<DEPLOY_DSH_PORT>/login`）** → verify 钩子：本方案 deploy 目录未带 verify.sh，安装器跳过自检钩子并提示 → 终端三段式摘要输出（访问地址/凭证打码/产物清单含 `reports/` 行）；部署报告自动生成于 `<DEPLOY_DIR>/reports/部署报告-<时间戳>.md`（`ins_write_report`，已实装）。selftest 结果落 `<DEPLOY_DIR>/selftest/results.json`（本方案无 `/selftest` 状态页）。

### 2.4 重复运行（幂等）

对已有部署再次运行 2.1 命令，安装器检测到既有部署后提供 **[U] 升级 / [R] 重置 / [V] 查看** 三选一：升级 = 按当前 `DEPLOY_IMAGE_TAG` 拉新镜像重组栈，数据卷与配置不动（详见第 6 章）；重置 = 重新问卷 + 快照留存 + 重组栈（`--force-recreate`），命名卷与数据不动、不删卷。套件形态等价：重跑 §2.1 标准命令选 `[U]升级`，非交互显式 `--upgrade`。

---

## 3 非交互部署

### 3.1 DEPLOY_* 参数对照表

环境变量与问卷项**一一同名对应**；全量提供即跳过问卷。全表分三层（详见部署方案 §4.1）：

**问卷契约五项**（与 deploy/questions.yaml 逐字一致）：

| 参数名 | 默认值 | 含义 | 示例 |
| --- | --- | --- | --- |
| `DEPLOY_DIR` | `~/devbox-dsh` | 部署工作目录（宿主路径） | `/opt/devbox-dsh` |
| `DEPLOY_DSH_PORT` | `8000` | Web 页面端口（宿主/TS 同端口） | `8010` |
| `DEPLOY_MAGPIE_UPSTREAM` | `http://magpie:3425` | Magpie 上游基址（依赖 magpie-gw 在役） | `http://magpie:3425` |
| `DEPLOY_ENABLE_DSH` | `1` | DSH 面板开关（1 启用 / 0 关闭） | `1` |
| `DEPLOY_IMAGE_TAG` | `latest` | 应用层镜像 tag | `dsh-9ff5b2c01236` |

**模板内部变量**（compose 模板引用；`DEPLOY_TS_AUTHKEY` 可经 ts_token 文件取值（问卷未采集时按 3.1/3.3 口径补充），其余带默认值，必要时经 `.env` 手工覆写）：

| 参数名 | 默认值 | 含义 |
| --- | --- | --- |
| `DEPLOY_TS_AUTHKEY` | 空 | tailscale 鉴权键；空值时 sidecar 日志打印交互登录 URL |
| `DEPLOY_TS_NODE_NAME` | `devbox-dsh` | TS 节点名 |
| `DEPLOY_SSH_PORT` | `2222` | SSH 宿主映射端口（<待实勘>，改值或置 0） |
| `DEPLOY_DEV_USER` | `dev` | 容器内用户名 |
| `DEV_USER_PASSWORD` / `ROOT_PASSWORD` | 模板内置 | 用户/根密码 |

**框架派生**（安装器注入，无需手填）：`DEPLOY_HOST_DIR` / `DEPLOY_IMAGE`（`仓库:tag`）/ `DEPLOY_UPSTREAM_CONTAINER`（框架默认 `devbox-ssh`，本方案 compose 未消费）。

### 3.2 非交互调用示例

```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/my-deploy:/work \
  -e DEPLOY_NONINTERACTIVE=1 \
  -e DEPLOY_DIR=~/devbox-dsh \
  -e DEPLOY_DSH_PORT=8010 \
  -e DEPLOY_MAGPIE_UPSTREAM=http://magpie:3425 \
  -e DEPLOY_ENABLE_DSH=1 \
  -e DEPLOY_IMAGE_TAG=latest \
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme devbox-dsh
```

约定：`DEPLOY_*` env 注入仅建议高级用途（自动化回归/CI 场景），常规部署走交互问卷；全量提供时按上表执行部署，不再询问，仅提供部分变量时缺失项走默认值（与 TTY 回车等效）；无 TTY 需 `DEPLOY_NONINTERACTIVE=1`；方案经 `--scheme` 指定（套件形态；仓内直跑亦可用 `DEPLOY_SOLUTION_ID` 或 `install.sh --scheme`）。答案落盘于 `<DEPLOY_DIR>/.env`，后续升级沿用。

### 3.3 TS_AUTHKEY 补充口径（当前实装）

**首选 ts_token 文件通道（§2.1 挂载行）**：宿主 `.secrets/ts_token`（两键 `TS_AUTHKEY` / `TS_API_KEY`）只读挂载 `/run/secrets/ts_token`，TS_AUTHKEY 从该文件取值（文件不打包入镜像、不入仓）。问卷未采集时的仓内口径：部署产物渲染完成后在 `<DEPLOY_DIR>/.env` 追加 `DEPLOY_TS_AUTHKEY=<key>`，再 `docker compose up -d --force-recreate`；置空则按 4.2 步骤①从 sidecar 日志取交互登录 URL 人工完成。

---

## 4 部署后验证

> **真机未部署：以下为首次部署的验证口径（契约推导），非实跑记录。**

### 4.1 安装器内置自检

本方案 deploy 目录未带 verify.sh，安装器跳过自检钩子并提示（带 verify.sh 的方案自动执行、失败仅告警不中断部署）。以下 4.2 为手动验证链，每步附预期输出；分级自检详见 `docs/部署方案集/devbox-dsh/测试方案.md`。

### 4.2 手动验证链

```bash
# ① 容器状态：预期两容器均 Up 且 healthy
docker ps --filter name=devbox-dsh --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
#   预期：devbox-dsh-ts（healthy，端口映射）＋ devbox-dsh（healthy，无独立端口列——共享 sidecar netns）

# ② dsh 服务探针：预期 OK
~/devbox-dsh/bin/svc status dsh
#   svc_status 追加容器内登录探针（compose healthcheck 同口径），200/30[12] 记 OK

# ③ 入口连通：预期 200（HomePage）或 302
curl -k -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8000/
curl -k -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8000/login

# ④ 上游连通断言（<待实勘④>：失败先查 magpie-gw 在役与网络挂接，见 1.4）
docker exec devbox-dsh curl -s -o /dev/null -w '%{http_code}\n' \
  http://magpie:3425/v1/models -H "Authorization: Bearer <usage-key>"   # 预期 200

# ⑤ MCP hub 连通断言：预期非 000（401/400 亦属可达）
docker exec devbox-dsh curl -s -o /dev/null -w '%{http_code}\n' \
  http://magpie:3425/mcp/magpie/hub/dsh

# ⑥ 分级自检（L1 全过才跑 L2；结果落 <DEPLOY_DIR>/selftest/results.json）
~/devbox-dsh/bin/svc test dsh --level all    # 退出码 0 = 全过

# ⑦ token 直开链接：预期输出一个含 token 的 /dsh/ 直开 URL（打开即自动登录）
docker exec devbox-dsh cat /run/devbox/dsh/url.txt
```

浏览器侧验证（按序）：

1. **面板登录**：打开 `https://<宿主IP>:8000/dsh/`。未带 token 时返回 401 / 登录提示属正常门控；用第⑦步输出的完整链接打开则**自动登录**（token 直开）。
2. **模型列表含 `our-free-model/*`**：面板新建会话，打开模型选择器，provider 选 **Magpie**——应见到 `our-free-model/kilo-auto/free`（默认模型）等条目（首播种子 23 个，另有 Magpie·Responses 侧 3 个）。列表为空 → 第④步未过 → 见 7.3。
3. **会话自检**：新会话发送一句话，模型正常回复 = `DSH → magpie /v1 → 模型` 全链路贯通。
4. **服务面抽查**：`https://<宿主IP>:8000/term`（Web 终端）、`/file-share`、`/`（HomePage）应可打开。
5. **TS 入口**（可选）：`https://<TS节点名>.<tailnet>.ts.net`（经 sidecar 发布，同端口）。

### 4.3 信任来源

从反代域名或新地址访问时，若面板提示「不信任的来源」：查看 `/run/devbox/dsh/trusted-hosts.txt`（容器内），安装器渲染的入口地址已列为信任项；额外信任项经 `DEVBOX_EXTRA_TRUSTED_HOSTS` 注入（该变量不经问卷，需要时手工追加到 `<DEPLOY_DIR>/.env` 后 `docker compose up -d --force-recreate` 生效）。该文件拒绝通配符与 `0.0.0.0`。

### 4.4 版本核对

```bash
docker exec devbox-dsh dsh --version        # 预期 0.2.2-rc.5（随 DEPLOY_IMAGE_TAG 而定）
docker exec devbox-dsh cat /opt/devbox/versions.json
```

---

## 5 日常使用

> svc 统一服务管理入口随部署落位 `<DEPLOY_DIR>/bin/svc`（本方案服务名 `dsh`）：`svc dsh status | test | logs | help`（动作全集与退出码见部署方案 §3.3 与测试方案 §1.1）。

### 5.1 两种使用模式

| 模式 | 入口 | 说明 |
| --- | --- | --- |
| 经典模式 | 浏览器 `https://<宿主IP>:<DEPLOY_DSH_PORT>/dsh/`（或 TS 入口） | DSH Web 面板：图形化管理会话、选择模型、安装插件/技能、调用 MCP 工具 |
| Headless 模式 | `/term` Web 终端，或 SSH 进入容器后命令行运行 `dsh` | 与面板共用同一 DSH 档案（`~/.dsh`）：模型、MCP、插件、技能配置一致 |

### 5.2 模型选择

- 模型选择器中 provider 为 **Magpie**；条目形如 `our-free-model/kilo-auto/free`，`our-free-model/…` 即网关侧真实模型 id（无 `magpie/` 前缀）。
- 默认模型 `our-free-model/kilo-auto/free`；常用代表：`our-free-model/deepseek-v4.1-flash-free`（128K）、`our-free-model/big-pickle`（131K）、`our-free-model/mimo-v2.6-flash-free`（1M，支持图像）、`our-free-model/scaledown/toolcall:free`（1M）。全量 23 个以面板模型选择器为准。
- 模型清单运行期由 Magpie 面板（Agents UI）管理；容器内种子文件为 `/run/wb-config/dsh/cordis.patch.yml`（只读源），落盘档案 `~/.dsh/cordis.patch.yml`（强推种子 = 删除档案内该文件后重启容器）。

### 5.3 MCP hub

内置 magpie-mcp 插件已连接 `<MAGPIE 上游>/mcp/magpie/hub/dsh`（streamable-http + Bearer 鉴权）：会话内可直接调用网关侧 MCP 工具。断线按指数退避自动重连（0.5s → 30s，最多 10 次）；超过次数后重启容器重连。注意该 URL **不在 `/v1` 自动迁移范围**——更换 `DEPLOY_MAGPIE_UPSTREAM` 后如遇 MCP 断连，见 7.4。

### 5.4 插件管理

- **安装**：面板内插件市场（索引 `https://dshopen.org/index.json`）检索安装。
- **内置清单**：镜像内置 22 项插件，构建期由 `gen-dsh-plugin-list.sh` 按 DSH 版本自动匹配兼容版本。
- **诊断**：插件安装/加载异常时，容器内运行 `dsh-plugin-doctor.sh` 自动归因（权限属主 / registry 网络 / 包兼容 / 残留锁），见 7.5。

### 5.5 凭证与 token

```bash
docker exec devbox-dsh cat /run/devbox/dsh/url.txt    # DSH 面板免登链接（含 token）
docker exec devbox-dsh cat /run/devbox/SERVICES.md    # 全部服务入口与凭证占位总览
```

凭证一律经环境变量间接引用（如 magpie usage key），不落明文；本文及 `SERVICES.md` 中出现的均为占位符。

### 5.6 常见操作

| 操作 | 命令 |
| --- | --- |
| 查看入口日志 | `docker logs --tail 100 devbox-dsh` |
| 查看面板日志（容器内） | `tail -50 /tmp/dsh-web.log` |
| 重启 DSH 面板面 | `docker restart devbox-dsh` |
| 进入容器 | `docker exec -it devbox-dsh bash` |
| svc 服务操作 | `~/devbox-dsh/bin/svc dsh status` / `svc dsh test --level all` / `svc dsh logs --tail 100` |
| 停止 / 启动本栈 | 在 `<DEPLOY_DIR>` 内 `docker compose stop` / `docker compose start`（compose 文件名固定 `compose.yml`；项目名 `devbox-dsh`） |
| 查看当前部署口径 | 查看 `<DEPLOY_DIR>/.env`（问卷答案落盘处） |

---

## 6 升级与回滚

### 6.1 升级 = 重复运行安装器

DSH 版本随镜像层交付，**没有运行期升级通道**（容器内 `npm -g` 升级 DSH 不持久，容器重建即失效）。升级唯一正道：

1. 重复第 2.1 条命令（或改 `DEPLOY_IMAGE_TAG` 后重跑）；
2. 安装器检测到既有部署 → 选 **[U] 升级**；
3. 按当前 `DEPLOY_IMAGE_TAG` 拉取新镜像层重组本栈（sidecar 不动或按需重建）；
4. 输出变更摘要（三段式：访问地址/凭证打码/产物清单）。

**镜像分层重建链**：`devbox-dsh → devbox-ssh:ssh → base / toolchain / core`（下游 FROM 上游 digest 固定）。上游基座镜像更新时 CI 自动重建下游并推 tag（ghcr 保留最近 3 版）；**运行侧升级始终走安装器**。

### 6.2 镜像 tag 与版本窗口

| tag 形态 | 含义 |
| --- | --- |
| `dsh-<hash12>` | 内容寻址，锁定具体 DSH 版本（升级前记下当前值，便于回滚） |
| `latest` | 滚动最新（CI 随 main 推进） |
| `<yyyyMMdd-HHmm>` | 时间戳快照 |

ghcr 远端按保留策略保留最近 **3** 个版本，即天然回滚窗口；升级前建议用 `docker exec devbox-dsh cat /opt/devbox/versions.json` 记录当前版本与对应 `dsh-<hash12>`。

### 6.3 --rollback

安装器在每次部署前留存快照（镜像 digest + 配置 hash）。对已有部署重跑安装器并附加 `--rollback` 即回到上一快照：

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme devbox-dsh --rollback
```

实装口径：快照落位 `<DEPLOY_DIR>/installer-snapshots/<时间戳>/`（digest/env.bak[0600]/env.hash/compose.yml），`--rollback` 回最新一份（单级，digest 固定重组栈并还原 .env）。更常用的回锚方式：`DEPLOY_IMAGE_TAG` 改回旧 `dsh-<hash12>` 重跑 [U]。

### 6.4 配置与数据保留

升级与回滚**不动**以下内容：`<DEPLOY_DIR>` 内 `.env` / compose（问卷口径延续）、DSH 档案数据（`./data` → 容器 `~/.dsh`：会话、插件、技能）、`./config` / `./mcp-servers` bind、`tailscale-state` 身份卷（预期卷名 `devbox-dsh_tailscale-state`，<待实勘>）。仅 **[R] 重置** 或显式删除卷才会清除。升级完成后按第 4 章验证链复核（重点：4.2 步骤③④⑦ 与模型列表）。

---

## 7 故障排查

### 7.1 排查工具链

```bash
docker logs --tail 200 devbox-dsh 2>&1 | less    # 入口钩子 + smoke + DSH 启动日志
docker logs --tail 100 devbox-dsh-ts             # TS sidecar：登录 URL / 入网状态
docker exec devbox-dsh tail -50 /tmp/dsh-web.log # DSH web 进程日志
docker exec devbox-dsh dsh-plugin-doctor.sh      # 插件故障归因
curl -k -H "Authorization: Bearer <usage-key>" https://<宿主IP>:8000/v1/...   # 需经网关形态时的可达性抽查
```

### 7.2 面板 5xx / 401

| 现象 | 原因 | 处置 |
| --- | --- | --- |
| `/dsh/` 503，文案「DSH 未启用（compose: ENABLE_DSH=1）」 | `DEPLOY_ENABLE_DSH=0` 门禁生效 | 重跑安装器改为 `1` |
| `/dsh/` 503（无门禁文案） | DSH web（3081）未起 | `docker logs devbox-dsh` 查启动钩子段；`tail /tmp/dsh-web.log`；`docker restart devbox-dsh` |
| `/dsh/` 401 | 正常门控（未带 token） | 用 `docker exec devbox-dsh cat /run/devbox/dsh/url.txt` 的 token 直开链接 |
| 提示「不信任的来源」 | 访问来源不在信任清单 | 查 `/run/devbox/dsh/trusted-hosts.txt`；经 `DEVBOX_EXTRA_TRUSTED_HOSTS` 追加 |

### 7.3 模型不出现 / 请求 401

| 现象 | 原因 | 处置 |
| --- | --- | --- |
| 模型选择器无 `our-free-model/*` 条目 | Magpie 上游不可达（magpie-gw 未在役或网络不通） | 先跑 4.2 步骤④断言；确认 magpie-gw 在役且 `DEPLOY_MAGPIE_UPSTREAM` 正确；跨栈名解析不通（<待实勘④>）→ 按总览 §6.3 网络挂接处置后 `docker compose up -d --force-recreate` |
| 会话请求 401 | usage key 未注入或失效 | 核对 `<DEPLOY_DIR>/.env` 中 magpie key 变量；重跑安装器重新渲染 |
| 配置残留 `{{MAGPIE_GW_URL}}` 占位符字样 | 手工改过档案配置、绕过启动渲染 | 还原后 `docker restart devbox-dsh` 让启动钩子重渲染 |

### 7.4 MCP 断连

| 现象 | 原因 | 处置 |
| --- | --- | --- |
| MCP 工具不可用，报连接失败 | 网关 MCP hub 不可达；或更换上游后 `/mcp/magpie/hub/dsh` URL 未更新（该 URL 不在 `/v1` 自动迁移范围） | 核对 `~/.dsh/cordis.patch.yml` 中 magpie-mcp 的 URL 指向当前上游；自动重连上限 10 次，超限后 `docker restart devbox-dsh` |

### 7.5 插件与权限修复链

插件安装/加载报错（典型 `EACCES`）→ 容器内运行 `dsh-plugin-doctor.sh`，按其归因处置：权限属主 → `chown -R dev ~/.dsh`（与测试前置自愈同款）；registry 网络 → 检查出口连通；包兼容 → 版本不匹配（内置清单已按 DSH 版本自动匹配，手工安装注意版本）；残留锁 → 按提示清理。仍失败 → 查深度条目。

### 7.6 其他常见条目

| 现象 | 处置 |
| --- | --- |
| 档案播种失败（日志含 seed-failed） | 查 `/run/devbox/dsh/seed-failed` 与磁盘水位（预检 1.2×，不足时自动回落硬链接）；清理磁盘后 `docker restart devbox-dsh` |
| 容器 unhealthy | 主容器 healthcheck 打 `/login`（auth-gate）、sidecar 打 `tailscale status`；按各自日志段归因 |
| sidecar 未入网 / 登录 URL 刷屏 | `DEPLOY_TS_AUTHKEY` 缺失或失效 → 按 3.3 补充；身份卷损坏 → 删 `tailscale-state` 卷重挂（节点重新注册） |
| 端口冲突（8000 被占 / SSH 2222 冲突） | 8000 归 devbox-gw——改 `DEPLOY_DSH_PORT`；SSH 2222 冲突 <待实勘>——改 `DEPLOY_SSH_PORT` 或置 0 关闭映射；全部入口路径不变 |

### 7.7 深度条目（docs/问题/）

以下案例位于基线仓库 `docs/问题/`，按现象对号入座：

- `troubleshooting-异常处理手册.md` —— 通用异常处置总册；
- `20261206-访问入口故障-Tailscale未启用与网关回源错配.md` —— 入口不通 / 回源错配；
- `20261209-skel-settings种子链与e2e-B11闭环-R38C.md` —— 配置种子链问题；
- `20261209-v65九项整改与crash-loop根因-magpie统一身份.md` —— 容器 crash-loop 根因与 magpie 身份统一。

---

## 附录A 引用文件清单（基线仓库路径）

| 文件 | 用途 |
| --- | --- |
| `docs/规范/24-使用手册编写规范.md` | 本文七章大纲与质量要求来源 |
| `docs/部署方案集/部署拓扑与依赖总览.md` | 部署事实源（形态/依赖/避让/部署顺序/真机实勘） |
| `docs/部署方案集/devbox-dsh/部署方案.md` · `测试方案.md` | 部署与测试细则（DEPLOY_* 全表 / svc L1/L2 / e2e 映射） |
| `solutions/devbox-dsh/deploy/questions.yaml` | 问卷五项契约（本文 2.2/3.1 与其逐字一致） |
| `solutions/devbox-dsh/deploy/templates/compose.yml.tmpl` | 两容器共享 netns 编排模板（sidecar/healthcheck/卷） |
| `solutions/devbox-dsh/deploy/svc.d/dsh.sh` | svc 插件（status 登录探针 / help 正文 / profile 提示） |
| `solutions/devbox-dsh/config/dsh/settings.yaml` | Magpie 双 provider 与模型清单（第一层） |
| `solutions/devbox-dsh/config/dsh/cordis.patch.yml` | 23 个 `our-free-model/*` 模型与 magpie-mcp（首播种子，运行期归 Magpie Agents UI 管理） |
| `solutions/devbox-dsh/config/dsh/plugin-sources.yaml` | 内置 22 项插件清单源 |
| `solutions/devbox-dsh/tools/build/gen-dsh-plugin-list.sh` · `plugin-version-match.sh` | 薄壳工具：插件清单生成与版本匹配 |
| `docs/tasks/方案集与完全重置方案-20261216.md` | v26 重置流程（R6 首次部署 / R7 一致性验证）与文档任务批次 |

## 修订历史

| 版本 | 日期 | 说明 |
| --- | --- | --- |
| v2.4 | 2026-12-16 | T-S4 套件镜像形态：§2.1 一条命令改五方案共用套件镜像 `deploy-suite:kit` 标准调用（契约 §1 逐字；旧 `devbox-dsh:kit` 用法段删除），补 /work 强制挂载、HOST_WORK 三级探测（零传参）、端口占用检测（占用重问/`--force-port`）、ts_token 挂载与部署报告自动生成行为说明（契约 §2 锚点）；TS_AUTHKEY 注明可从 ts_token 文件取值（§2.2/§3.1/§3.3 口径更新）；§2.3/§2.4 补部署报告自动生成与套件幂等等价；§3.2 非交互示例改套件形态并注明 env 注入仅高级用途；§6.3 回滚命令改套件形态 |
| v2.3 | 2026-12-16 | v26 sidecar 形态对齐（T-D2）：**如实标注「真机当前未部署，本手册为首次部署指南」**；形态改为 devbox-dsh 主容器 + devbox-dsh-ts tailscale sidecar 共享 netns（作废 v2.1/v2.2 的「devbox-gw 统一代理、sidecar 挂本容器 netns」v22-GW 口径）；问卷改五项（删 DEPLOY_MODE / DEPLOY_UPSTREAM_CONTAINER）；服务清单按新端口面重排（8000 宿主/TS 同端口；SSH 映射 <待实勘>）；1.4 改为 magpie-gw 栈先行依赖（跨栈连通 <待实勘④>）；验证链换 svc dsh 探针 + 上游/MCP hub 断言 + selftest；容器名全文 devbox→devbox-dsh；升级章补镜像分层重建链与 digest 回锚 |
| v2.2 | 2026-12-15 | installer 对齐销账（feat/v23-installer-final）：幂等菜单/重置范围、无 TTY 口径、verify 钩子（本方案未带薄壳→跳过）、摘要三段式、SSH 映射模板口径、快照与 `--rollback` 按实装核销 |
| v2.1 | 2026-12-15 | 网关化决议修订（v22-GW，已被 v2.3 取代）：定位纠正与问卷 5+2 项口径 |
| v2.0 | 2026-12-15 | 刀口版重写：按 `docs/规范/24-使用手册编写规范.md` 七章大纲组织；一键部署口径改为 kit 安装器 |
| v1.0 | 2026-12-15 | 首版：自 `solutions/devbox-dsh/docs/使用手册.md` 上收为骨架版 |
