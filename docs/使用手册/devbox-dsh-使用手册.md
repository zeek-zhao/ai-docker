# devbox-dsh 使用手册

> ⚠ **v22-draft（网关化目标态，待阶段三实施验收）**：本手册按 v22-GW 网关化决议修订——devbox-dsh 定位为「基座 + DSH 组件 + Magpie 上游接线的**应用容器**」，对外入口统一由 devbox-gw 网关代理（sidecar 模式挂本容器 netns），**本容器不自持对外入口**；部署形态目标态＝两容器（dsh 主容器 + devbox-gw 网关）。阶段三实施验收通过前，本标注不得撤销。

| 项目 | 内容 |
| --- | --- |
| 文档 | `docs/使用手册/devbox-dsh-使用手册.md` |
| 版本 | v2.1（v22-GW 网关化决议 · 定位纠正版） |
| 日期 | 2026-12-15 |
| 维护人 | zeek.zhao |
| 读者假设 | 拿不到代码仓库，手里只有 kit 镜像和一台 Linux 宿主（`docs/规范/24-使用手册编写规范.md` 刀口原则） |

> **口径说明（诚实性声明）**
>
> - 本文事实源：`solutions/devbox-dsh/`（`config/dsh/` 配置契约、`tools/build/` 薄壳工具、`tests/smoke.bats` B10.5）、`docs/方案/devbox-dsh-01-方案.md`、骨架版 v1.0、`docs/tasks/整改方案-20261215b.md` §7/§8。DSH 版本 **0.2.2-rc.5** 为 ghcr devbox-dsh 镜像层运行实例实测（`dsh --version` 与 `/opt/devbox/versions.json` 两处一致）。
> - 一键部署安装器（kit installer）按 `docs/tasks/整改方案-20261215b.md` §7 与本文并行开发，**本文即其验收标准**：问卷七项（本方案五项＋网关联动两项）参数名与默认值与 installer 代理共享终稿口径（逐字一致）。「<待 installer 对齐>」标注已于 2026-12-15（feat/v23-installer-final）逐条销账为实装口径。
> - 本文所有凭证一律使用占位符，不含真实密钥；示例中的 `<宿主IP>`、`<hash12>`、`<网关Key>` 等按尖括号占位符约定替换。

---

## 1 你将得到什么

### 1.1 一句话定位

devbox-dsh ＝「**基座 + DSH 组件 + Magpie 上游接线**的应用容器」方案：一条 `docker run` 命令跑完问卷后，你得到**两容器目标态**——`devbox`（DSH 应用层主容器：基座服务面 + DSH + Magpie 上游接线）＋ `devbox-gw`（通用网关容器：tailscaled〔可选〕＋Caddy＋代理生成器，**sidecar 模式挂本容器 netns**）。本容器**不自持对外入口**，DSH 面板统一经 devbox-gw 网关从 `https://<宿主IP>:8000/` 访问（入口验证见 devbox-gw 使用手册第 4 章）。

> v22-GW 决议前旧形态为「共享栈三容器」（devbox / devbox-gw sidecar / magpie），收敛切换待实施验收；切换完成前现役栈仍按旧形态运行。

### 1.2 服务清单与端口

唯一必开的宿主端口是 `8000`（问卷项 `DEPLOY_DSH_PORT`，可改）。v22 目标态下端口发布面与 TLS 终结在 **devbox-gw 网关容器**（sidecar 模式挂本容器 netns，宿主端口 = 容器端口同值映射）；本容器内 Caddy 仅做栈内反代。

| 服务 | 入口路径 | 容器内端口 | 说明 |
| --- | --- | --- | --- |
| DSH 面板 | `/dsh/` | 3081（`devbox`） | 主交付物：DeepSeek Harness Web 面板，经 Caddy 反代并剥除 `/dsh` 前缀 |
| Magpie 网关 | `/v1/*` | 3425（`magpie`，栈内） | OpenAI 兼容 API（`/v1/chat/completions` 等），DSH 全部模型请求的上游 |
| Magpie 面板 | `/magpie/` | 3430（`magpie`，栈内） | 模型清单 / Agents UI 管理（销账：v22 契约本方案问卷五项不含面板反代渲染项，`DEPLOY_MAGPIE_UPSTREAM` 指向外部网关；栈内 3430 行属 213 现役栈形态，面板路由以 compose 模板渲染产物为准） |
| MCP hub | 栈内直连 | 3425（`magpie`，栈内） | `<MAGPIE 上游>/mcp/magpie/hub/dsh`，供 DSH 内置 magpie-mcp 插件连接 |
| HomePage 导航 | `/` | 3000（`devbox`） | 服务入口导航页 |
| Web 终端 | `/term` | 7681（`devbox`） | ttyd 终端，Headless 模式入口之一 |
| 文件共享 | `/file-share` | 8081（`devbox`） | filebrowser |
| 系统视图 | `/sys-share` | 8082（`devbox`） | filebrowser（系统侧视图） |
| 门禁 | `/login` | 9090（`devbox`） | auth-gate，入口转发认证 |
| SSH | 容器 22 | 可选宿主映射 | 销账：映射由 compose 模板提供（`${DEPLOY_SSH_PORT:-2222}:22`），问卷不含该项；改端口在 `<DEPLOY_DIR>/.env` 设 `DEPLOY_SSH_PORT` 后 `docker compose up -d --force-recreate` |

> 3425/3430 为上游栈内端口，**不发布到宿主**；宿主侧一切流量统一经 devbox-gw 网关 8000 入口（v22 目标态）。

### 1.3 与 devbox-ssh 的关系（镜像依赖）

`ghcr.io/zeek-zhao/devbox-dsh` 镜像是在 `devbox-ssh:ssh` 基座镜像（digest 固定）之上叠加 DSH 应用层差量构成：基座提供 Caddy / auth-gate / HomePage / ttyd / filebrowser / sshd 等服务面与工具链，本方案只加 DSH 全局安装、档案种子（settings.yaml / cordis.patch.yml / plugin-sources.yaml）、启动钩子与插件清单。对读者而言**一个镜像装齐全部**，无需了解分层细节（见 `docs/方案/devbox-dsh-01-方案.md`）。

### 1.4 与 magpie 的关系（模型上游）

DSH 自身不带模型。Magpie 上游（经 `DEPLOY_MAGPIE_UPSTREAM` 接线，默认 `http://magpie:3425`）承担三件事：

1. **模型网关**：OpenAI 兼容 `/v1` API（问卷项 `DEPLOY_MAGPIE_UPSTREAM` 默认 `http://magpie:3425`，即栈内容器名直连）；
2. **模型清单**：DSH 模型选择器中 provider 名为 **Magpie**，模型 id 形如 `our-free-model/*`（如 `our-free-model/kilo-auto/free`）——`our-free-model/…` 即网关侧真实模型 id，**无 `magpie/` 前缀**（`Magpie ·` 只是 DSH 侧 provider 显示前缀）；
3. **MCP hub**：`/mcp/magpie/hub/dsh`，DSH 会话内可直接调用网关侧 MCP 工具。

若你已有外部 Magpie 网关，问卷中把 `DEPLOY_MAGPIE_UPSTREAM` 改为该地址即可（销账：外部上游为纯 `.env` 配置项——本方案 compose 不含 magpie 容器，改 `DEPLOY_MAGPIE_UPSTREAM` 后 `docker compose up -d --force-recreate` 生效）。

> v22 目标态部署形态＝两容器（dsh 主容器 + devbox-gw 网关）；上游 Magpie 容器的归属（同栈保留 or 由 magpie-gw 方案提供）随阶段三实施收敛（`<待 contract 对齐>`）。

### 1.5 版本与资源要求

| 项目 | 要求 |
| --- | --- |
| 宿主 | Linux + Docker（含 compose 插件）；挂载 `/var/run/docker.sock` 供安装器编排共享栈 |
| 端口 | `DEPLOY_DSH_PORT`（默认 8000）未被占用 |
| 磁盘 | 预留数 GB（镜像拉取 + DSH 档案播种，播种前有 1.2× 空间预检） |
| 网络 | 可达 ghcr.io（拉镜像）；浏览器可达 `<宿主IP>:8000` |
| DSH 版本 | 0.2.2-rc.5（随镜像交付，见第 6 章升级口径） |
| 内置插件 | 22 项清单随镜像交付，构建期按 DSH 版本自动匹配兼容版本 |

---

## 2 一键部署

### 2.1 一条命令

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock ghcr.io/zeek-zhao/devbox-dsh:kit
```

- `-it`：交互式问卷；`--rm`：安装容器退出即清理（安装器不驻留）；
- `-v /var/run/docker.sock:/var/run/docker.sock`：安装器经由宿主 Docker daemon 在宿主上编排共享栈（部署产物落在宿主的 `DEPLOY_DIR`，不在安装容器内）；
- 镜像缺失时自动从 ghcr.io 拉取。

### 2.2 问卷逐项讲解

问卷共七项（本方案五项 ＋ devbox-gw 网关联动两项），**回车即采纳默认值**（默认值即本节表格所列终稿口径）：

| 问卷项 | 默认值 | 含义 | 修改建议 |
| --- | --- | --- | --- |
| `DEPLOY_DIR` | `~/devbox-dsh` | 部署工作目录（宿主路径）：compose、`.env`、数据卷落位处 | 部署多套实例时换目录隔离 |
| `DEPLOY_DSH_PORT` | `8000` | 对外统一端口（TLS，宿主端口 = 容器端口同值映射） | 与 magpie-gw 等其他栈共存时避让（如 8001）；改动后所有入口路径不变、仅端口变 |
| `DEPLOY_MAGPIE_UPSTREAM` | `http://magpie:3425` | Magpie 网关上游基址：OpenAI 兼容 `/v1` 与 MCP hub 的反代目标（栈内容器名直连） | 已有外部网关时填其地址 |
| `DEPLOY_ENABLE_DSH` | `1` | DSH 面板开关：`1` 启用；`0` 时 `/dsh/` 返回 503「DSH 未启用（compose: ENABLE_DSH=1）」 | 暂不用面板、只要基座服务面时置 0 |
| `DEPLOY_IMAGE_TAG` | `latest` | 应用层镜像 tag：`latest` 滚动最新，或 `dsh-<hash12>` 锁定具体 DSH 版本 | 生产建议锁 `dsh-<hash12>`（见第 6 章） |
| `DEPLOY_MODE` | `sidecar` | 网关联动：网关双模式（sidecar＝挂主容器 netns、网关不发布端口；见 devbox-gw 手册 1.3） | 独立网关形态才改 |
| `DEPLOY_UPSTREAM_CONTAINER` | `devbox-dsh` | 网关联动：网关挂接的主容器名（本方案主容器） | 主容器名定制时同步改 |

### 2.3 问卷之后发生什么

问卷确认后，安装器按序执行：渲染 compose 与 `.env`（落 `DEPLOY_DIR`）→ 拉取 `ghcr.io/zeek-zhao/devbox-dsh:<DEPLOY_IMAGE_TAG>` 与配套镜像 → 依 `devbox-gw → devbox` 顺序启动（两容器目标态；Magpie 上游随部署清单，见 `DEPLOY_MAGPIE_UPSTREAM` 说明，`<待 contract 对齐>`）→ 栈全部容器 running 后自动跑方案 `verify.sh`（本方案 deploy 目录未带 verify.sh 时提示跳过）→ 终端摘要输出（三段式：访问地址/凭证打码/产物清单；本方案未带自检薄壳，4.2 手动复核链即自检口径）。

### 2.4 重复运行（幂等）

对已有部署再次运行 2.1 命令，安装器检测到既有部署后提供 **[U] 升级 / [R] 重置 / [V] 查看** 三选一：升级 = 按当前 `DEPLOY_IMAGE_TAG` 拉新镜像重组栈，数据卷与配置不动（详见第 6 章）；重置 = 重新问卷 + 快照留存 + 重组栈（`--force-recreate`），命名卷与数据不动、不删卷（实装口径；交互菜单字面已明示「数据卷保留」）。

---

## 3 非交互部署

### 3.1 DEPLOY_* 参数对照表

环境变量与问卷项**一一同名对应**；全量提供即跳过问卷：

| 参数名 | 默认值 | 含义 | 示例 |
| --- | --- | --- | --- |
| `DEPLOY_DIR` | `~/devbox-dsh` | 部署工作目录（宿主路径） | `/opt/devbox-dsh` |
| `DEPLOY_DSH_PORT` | `8000` | 对外统一端口（TLS） | `8001` |
| `DEPLOY_MAGPIE_UPSTREAM` | `http://magpie:3425` | Magpie 网关上游基址 | `http://magpie:3425` |
| `DEPLOY_ENABLE_DSH` | `1` | DSH 面板开关（1 启用 / 0 关闭） | `1` |
| `DEPLOY_IMAGE_TAG` | `latest` | 应用层镜像 tag | `dsh-9ff5b2c01236` |
| `DEPLOY_MODE` | `sidecar` | 网关联动：网关双模式 | `sidecar` |
| `DEPLOY_UPSTREAM_CONTAINER` | `devbox-dsh` | 网关联动：网关挂接的主容器名 | `devbox-dsh` |

### 3.2 非交互调用示例

```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -e DEPLOY_DIR=~/devbox-dsh \
  -e DEPLOY_DSH_PORT=8000 \
  -e DEPLOY_MAGPIE_UPSTREAM=http://magpie:3425 \
  -e DEPLOY_ENABLE_DSH=1 \
  -e DEPLOY_IMAGE_TAG=latest \
  -e DEPLOY_MODE=sidecar \
  -e DEPLOY_UPSTREAM_CONTAINER=devbox-dsh \
  ghcr.io/zeek-zhao/devbox-dsh:kit
```

约定：`DEPLOY_*` 全量提供时按上表执行部署，不再询问；仅提供部分变量时，缺失项走默认值（实装口径：无 TTY 需 `DEPLOY_NONINTERACTIVE=1`，缺项自动取默认值与 TTY 回车等效；方案经 `DEPLOY_SOLUTION_ID` 或 `install.sh --scheme` 指定）。答案落盘于 `<DEPLOY_DIR>/.env`，后续升级沿用。

---

## 4 部署后验证

### 4.1 安装器内置自检

部署结束时安装器自动执行自检并输出结果（容器健康 / 入口连通 / 模型上游可达）——实装口径：本方案 deploy 目录未带 verify.sh，安装器跳过自检钩子并提示；带 verify.sh 的方案自动执行、失败仅告警不中断部署。以下 4.2 为手动复核链，每步附预期输出。

### 4.2 手动验证链

```bash
# ① 容器状态：预期 devbox（主容器，healthy）与 devbox-gw（网关 sidecar）均 Up（两容器目标态；现役切换前旧形态另含 magpie，见 1.1）
docker ps --filter name=devbox --filter name=magpie \
  --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'

# ② 入口连通：预期 200（HomePage）或 302
curl -k -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8000/
curl -k -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8000/login

# ③ DSH 面板进程自检：预期日志含 [smoke] ✓ DSH(3081)（90-smoke 各服务面逐行 ✓）
docker logs devbox 2>&1 | grep -E '\[smoke\]'

# ④ token 直开链接：预期输出一个含 token 的 /dsh/ 直开 URL（指向本机 8000 入口，打开即自动登录）
docker exec devbox cat /run/devbox/dsh/url.txt
```

浏览器侧验证（按序）：

1. **面板登录**：打开 `https://<宿主IP>:8000/dsh/`。未带 token 时返回 401 / 登录提示属正常门控；用第 ④ 步输出的完整链接打开则**自动登录**（token 直开）。
2. **模型列表含 `our-free-model/*`**：面板新建会话，打开模型选择器，provider 选 **Magpie**——应见到 `our-free-model/kilo-auto/free`（默认模型）等 `our-free-model/*` 条目（首播种子 23 个，另有 Magpie·Responses 侧 3 个）。列表为空 → 见 7.3。
3. **会话自检**：新会话发送一句话，模型正常回复 = `DSH → magpie /v1 → 模型` 全链路贯通。
4. **服务面抽查**：`https://<宿主IP>:8000/term`（Web 终端）、`/file-share`、`/`（HomePage）应可打开。

> 入口三链路（LAN `http://<LAN_IP>:8000/` ／ TS `https://<TS_IP>/` ／ 短域名 `https://<服务短名>/`）由 devbox-gw 网关统一提供与验证，**验证方法见 devbox-gw 使用手册第 4 章**；本容器不自持对外入口。

### 4.3 信任来源

从反代域名或新地址访问时，若面板提示「不信任的来源」：查看 `/run/devbox/dsh/trusted-hosts.txt`（容器内），安装器渲染的入口地址已列为信任项；额外信任项经 `DEVBOX_EXTRA_TRUSTED_HOSTS` 注入（销账：该变量不经问卷，需要时手工追加到 `<DEPLOY_DIR>/.env` 后 `docker compose up -d --force-recreate` 生效）。该文件拒绝通配符与 `0.0.0.0`。

### 4.4 版本核对

```bash
docker exec devbox dsh --version        # 预期 0.2.2-rc.5（随 DEPLOY_IMAGE_TAG 而定）
docker exec devbox cat /opt/devbox/versions.json
```

---

## 5 日常使用

### 5.1 两种使用模式

| 模式 | 入口 | 说明 |
| --- | --- | --- |
| 经典模式 | 浏览器 `https://<宿主IP>:8000/dsh/` | DSH Web 面板：图形化管理会话、选择模型、安装插件/技能、调用 MCP 工具 |
| Headless 模式 | `/term` Web 终端，或 SSH 进入容器后命令行运行 `dsh` | 与面板共用同一 DSH 档案（`/home/dev/data/.dsh`）：模型、MCP、插件、技能配置一致 |

### 5.2 模型选择

- 模型选择器中 provider 为 **Magpie**；条目形如 `our-free-model/kilo-auto/free`，`our-free-model/…` 即网关侧真实模型 id（无 `magpie/` 前缀）。
- 默认模型 `our-free-model/kilo-auto/free`；常用代表：`our-free-model/deepseek-v4.1-flash-free`（128K）、`our-free-model/big-pickle`（131K）、`our-free-model/mimo-v2.6-flash-free`（1M，支持图像）、`our-free-model/scaledown/toolcall:free`（1M）。全量 23 个以面板模型选择器为准。
- 模型清单运行期由 Magpie 面板（Agents UI）管理；容器内种子文件为 `/run/wb-config/dsh/cordis.patch.yml`（只读源），落盘档案 `~/.dsh/cordis.patch.yml`（强推种子 = 删除档案内该文件后重启容器）。

### 5.3 MCP hub

内置 magpie-mcp 插件已连接 `<MAGPIE 上游>/mcp/magpie/hub/dsh`（streamable-http + Bearer 鉴权）：会话内可直接调用网关侧 MCP 工具。断线按指数退避自动重连（0.5s → 30s，最多 10 次）；超过次数后重启容器重连。注意该 URL 不在 `/v1` 自动迁移范围——更换 `DEPLOY_MAGPIE_UPSTREAM` 后如遇 MCP 断连，见 7.4。

### 5.4 插件管理

- **安装**：面板内插件市场（索引 `https://dshopen.org/index.json`）检索安装。
- **内置清单**：镜像内置 22 项插件，构建期由 `gen-dsh-plugin-list.sh` 按 DSH 版本经 `plugin-version-match.sh` 自动匹配兼容版本（B10.5 保证 Magpie 独立模式下匹配器不因缺 `--dsh` 报错）。
- **诊断**：插件安装/加载异常时，容器内运行 `dsh-plugin-doctor.sh` 自动归因（权限属主 / registry 网络 / 包兼容 / 残留锁），见 7.5。

### 5.5 凭证与 token

```bash
docker exec devbox cat /run/devbox/dsh/url.txt    # DSH 面板免登链接（含 token）
docker exec devbox cat /run/devbox/SERVICES.md    # 全部服务入口与凭证占位总览
```

凭证一律经环境变量间接引用（如网关 usage key），不落明文；本文及 `SERVICES.md` 中出现的均为占位符。

### 5.6 常见操作

| 操作 | 命令 |
| --- | --- |
| 查看入口日志 | `docker logs --tail 100 devbox` |
| 查看面板日志（容器内） | `tail -50 /tmp/dsh-web.log` |
| 重启 DSH 面板面 | `docker restart devbox` |
| 进入容器 | `docker exec -it devbox bash` |
| 停止 / 启动共享栈 | 在 `<DEPLOY_DIR>` 内 `docker compose stop` / `docker compose start`（compose 文件名固定 `compose.yml`；项目名取 questions.yaml project 元数据、缺省=方案 id `devbox-dsh`） |
| 查看当前部署口径 | 查看 `<DEPLOY_DIR>/.env`（问卷答案落盘处） |

---

## 6 升级与回滚

### 6.1 升级 = 重复运行安装器

DSH 版本随镜像层交付，**没有运行期升级通道**（容器内 `npm -g` 升级 DSH 不持久，容器重建即失效）。升级唯一正道：

1. 重复第 2.1 条命令（或改 `DEPLOY_IMAGE_TAG` 后重跑）；
2. 安装器检测到既有部署 → 选 **[U] 升级**；
3. 按当前 `DEPLOY_IMAGE_TAG` 拉取新镜像层重组共享栈（`devbox-gw` / `magpie` 不动或按需重建）；
4. 自动跑 verify 钩子（本方案未带则跳过）并输出变更摘要（实装三段式：访问地址/凭证打码/产物清单）。

### 6.2 镜像 tag 与版本窗口

| tag 形态 | 含义 |
| --- | --- |
| `dsh-<hash12>` | 内容寻址，锁定具体 DSH 版本（升级前记下当前值，便于回滚） |
| `latest` | 滚动最新（CI 随 main 推进） |
| `<yyyyMMdd-HHmm>` | 时间戳快照 |

ghcr 远端按保留策略保留最近 **3** 个版本，即天然回滚窗口；升级前建议用 `docker exec devbox cat /opt/devbox/versions.json` 记录当前版本与对应 `dsh-<hash12>`。

### 6.3 --rollback

安装器在每次部署前留存快照（镜像 digest + 配置 hash）。对已有部署重跑安装器并附加 `--rollback` 即回到上一快照：

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  ghcr.io/zeek-zhao/devbox-dsh:kit --rollback
```

实装口径：快照落位 `<DEPLOY_DIR>/installer-snapshots/<时间戳>/`（digest/env.bak[0600]/env.hash/compose.yml），`--rollback` 回最新一份（单级，digest 固定重组栈并还原 .env）。

### 6.4 配置与数据保留

升级与回滚**不动**以下内容：`<DEPLOY_DIR>` 内 `.env` / compose（问卷口径延续）、DSH 档案数据卷（`~/.dsh`：会话、插件、技能）、`tailscale-state` 身份卷、magpie 数据卷。仅 **[R] 重置** 或显式删除卷才会清除。升级完成后按第 4 章验证链复核（重点：4.2 步骤 ②④ 与模型列表）。

---

## 7 故障排查

### 7.1 排查工具链

```bash
docker logs --tail 200 devbox 2>&1 | less        # 入口钩子 + smoke + DSH 启动日志
docker exec devbox tail -50 /tmp/dsh-web.log     # DSH web 进程日志
docker exec devbox dsh-plugin-doctor.sh          # 插件故障归因
curl -k -H "Authorization: Bearer <网关Key>" https://<宿主IP>:8000/v1/models   # 网关可达性
```

### 7.2 面板 5xx / 401

| 现象 | 原因 | 处置 |
| --- | --- | --- |
| `/dsh/` 503，文案「DSH 未启用（compose: ENABLE_DSH=1）」 | `DEPLOY_ENABLE_DSH=0` 门禁生效 | 重跑安装器改为 `1` |
| `/dsh/` 503（无门禁文案） | DSH web（3081）未起；Caddy 上游探测约 2s 后兜底返回 503（非 502） | `docker logs devbox` 查 60-dsh 钩子段；`tail /tmp/dsh-web.log`；`docker restart devbox` |
| `/dsh/` 401 | 正常门控（未带 token） | 用 `docker exec devbox cat /run/devbox/dsh/url.txt` 的 token 直开链接 |
| 提示「不信任的来源」 | 访问来源不在信任清单 | 查 `/run/devbox/dsh/trusted-hosts.txt`；经 `DEVBOX_EXTRA_TRUSTED_HOSTS` 追加 |

### 7.3 模型不出现 / 请求 401

| 现象 | 原因 | 处置 |
| --- | --- | --- |
| 模型选择器无 `our-free-model/*` 条目 | Magpie 上游不可达或 usage key 缺失 | 启动日志找 45-gw 告警「DSH provider 将无法通过网关鉴权」；`docker exec devbox curl -s http://magpie:3425/v1/models -H "Authorization: Bearer <网关Key>"` 探测；确认 `DEPLOY_MAGPIE_UPSTREAM` 可达后重启 `devbox` |
| 会话请求 401 | 网关 usage key 未注入或失效 | 核对 `<DEPLOY_DIR>/.env` 中网关 key 变量；重跑安装器重新渲染 |
| 配置残留 `{{MAGPIE_GW_URL}}` 占位符字样 | 手工改过档案配置、绕过启动渲染 | 还原后 `docker restart devbox` 让启动钩子重渲染 |

### 7.4 MCP 断连

| 现象 | 原因 | 处置 |
| --- | --- | --- |
| MCP 工具不可用，报连接失败 | 网关 MCP hub 不可达；或更换上游后 `/mcp/magpie/hub/dsh` URL 未更新（该 URL 不在 `/v1` 自动迁移范围） | 核对 `~/.dsh/cordis.patch.yml` 中 magpie-mcp 的 URL 指向当前上游；自动重连上限 10 次，超限后 `docker restart devbox` |

### 7.5 插件与权限修复链

插件安装/加载报错（典型 `EACCES`）→ 容器内运行 `dsh-plugin-doctor.sh`，按其归因处置：权限属主 → `chown -R dev ~/.dsh`（与测试前置自愈同款）；registry 网络 → 检查出口连通；包兼容 → 版本不匹配（内置清单已按 DSH 版本自动匹配，手工安装注意版本）；残留锁 → 按提示清理。仍失败 → 查深度条目。

### 7.6 其他常见条目

| 现象 | 处置 |
| --- | --- |
| 档案播种失败（日志含 seed-failed） | 查 `/run/devbox/dsh/seed-failed` 与磁盘水位（预检 1.2×，不足时自动回落硬链接）；清理磁盘后 `docker restart devbox` |
| 容器 unhealthy | 健康探测打在 `/login`（auth-gate）；`docker logs devbox` 查 Caddy / auth-gate 段 |
| `devbox-gw` 未入网 | Tailscale 身份卷或鉴权未就绪；查看 `docker logs devbox-gw`；TS 四类故障与处置见 devbox-gw 使用手册第 7 章 |
| 端口冲突（8000 被占） | 重跑安装器改 `DEPLOY_DSH_PORT`；全部入口路径不变 |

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
| `docs/方案/devbox-dsh-01-方案.md` | 方案范围 / 拓扑 / 配置契约（内部实现细节以该文为准） |
| `solutions/devbox-dsh/config/dsh/settings.yaml` | Magpie 双 provider 与模型清单（第一层） |
| `solutions/devbox-dsh/config/dsh/cordis.patch.yml` | 23 个 `our-free-model/*` 模型与 magpie-mcp（首播种子，运行期归 Magpie Agents UI 管理） |
| `solutions/devbox-dsh/config/dsh/plugin-sources.yaml` | 内置 22 项插件清单源 |
| `solutions/devbox-dsh/tools/build/gen-dsh-plugin-list.sh` · `plugin-version-match.sh` | 薄壳工具：插件清单生成与版本匹配（B10.5） |
| `solutions/devbox-dsh/tests/smoke.bats` | B10.5：`--magpie` 独立模式不因缺 `--dsh` 报错 |
| `docs/tasks/整改方案-20261215b.md` §7/§8 | kit 安装器设计（/opt/installer 结构、幂等/快照/rollback）与手册先行原则 |
| `docs/使用手册/devbox-dsh-使用手册.md` | 本文（v2.1 定位纠正版，自 v1.0 骨架版 / v2.0 刀口版演进） |

## 修订历史

| 版本 | 日期 | 说明 |
| --- | --- | --- |
| v2.1 | 2026-12-15 | 网关化决议修订（v22-GW）：定位纠正——「基座 + DSH 组件 + Magpie 上游接线的应用容器；对外入口由 devbox-gw 网关统一代理（sidecar 挂本容器 netns），本容器不自持对外入口」；部署形态目标态两容器；问卷契约 5+2 项（网关联动 DEPLOY_MODE / DEPLOY_UPSTREAM_CONTAINER）；第 4 章入口三链路指向网关验证章节 |
| v2.2 | 2026-12-15 | installer 对齐销账（feat/v23-installer-final）：幂等菜单/重置范围、无 TTY 口径、verify 钩子（本方案未带薄壳→跳过）、摘要三段式、SSH 映射模板口径（`DEPLOY_SSH_PORT:-2222`）、快照与 `--rollback` 按实装核销 |
| v1.0 | 2026-12-15 | 首版：自 `solutions/devbox-dsh/docs/使用手册.md` 上收为骨架版（仅迁移结构，未改写） |
| v2.0 | 2026-12-15 | 刀口版重写：按 `docs/规范/24-使用手册编写规范.md` 七章大纲组织；一键部署口径改为 kit 安装器（问卷讲解 + DEPLOY_* 对照表）；面向只有镜像的读者 |
