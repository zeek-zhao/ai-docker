# mcp-gw 使用手册（部署与运维 · from-zero 口径）
> **v22 上收注记（2026-12-15）**：本手册自 solutions/mcp-gw/docs/使用手册.md 整体上收至 docs/使用手册/。内容未改写；按 docs/24-使用手册编写规范 的 7 章结构重写列入阶段二。

| 条目 | 内容 |
|---|---|
| 文档编号 | `solutions/mcp-gw/docs/使用手册.md` |
| 版本 | v1.0 |
| 日期 | 2026-12-15 |
| 状态 | 生效 |
| 编制 | zeek.zhao |
| 读者假设 | from-zero 新运维：不要求预先了解本仓库与 mcp-suite 历史，按章节顺序即可完成部署与日常运维 |
| 取证基线 | `origin/main` @ `2f66b32`（2026-12-15，含 mcp-suite 退役与三分区/CI 修复） |

> 正文约定：本手册全部命令、参数、端口、路径均与仓库实况逐一核对后编写；实况中不存在的功能不写入本手册。取证来源：`README.md`、`docs/01-方案总览.md`、`docs/03-验证记录.md`、`docs/04-变更记录.md`、仓库根 `docs/GAP-REQ-001-mcp-gw-差距与待办.md`、`deploy-up.sh`、`entrypoint.sh`、`docker-compose.yml`、`Dockerfile`、`config/mcp-gw.example.yaml`、`tools/{runtime,ops,build}/`、`tests/`、`.github/workflows/mcp-gw-build.yml`。

---

## 1 方案是什么

### 1.1 一句话定位

mcp-gw 是**四站 MCP 统一网关**：单个容器镜像承载 Gerrit / Atlassian / GitHub / Jenkins 四站 MCP server（每实例一个 supergateway 进程，stdio→streamableHttp 桥），由 Caddy 对外暴露**唯一端口**（默认 8888，HTTPS）。配置是唯一输入：镜像内置全部代码与工具，部署时只提供一份 `mcp-gw.yaml`，容器启动即按配置全量初始化（校验 → 渲染 → supervisord 拉起全部服务）。

### 1.2 架构形态

```
宿主 8888 ──> mcp-gw 容器（唯一暴露面）
              └─ Caddy :8888（tls internal，可配 http）
                  ├─ /mcp/gerrit/*        ── rewrite /mcp ─> supergateway :9101 ─> gerrit launcher.py（venv）
                  ├─ /mcp/atlassian/*     ── rewrite /mcp ─> supergateway :9102 ─> atlassian launcher.py（venv）
                  ├─ /mcp/github/*        ─> supergateway :9103 ─> github launcher.mjs（node）
                  ├─ /mcp/jenkins-site-a/* ─> supergateway :9104 ─> jenkins launcher.mjs（node）
                  └─ /healthz（内置自检）
              supervisord：caddy + 每实例一个 [program:mcp-<svc>-<id>]
```

- 容器**无状态**：compose 零数据卷挂载（仅配置单文件只读挂载），删除重建即按配置原样拉起；数据面在备份仓快照。
- 四站实例端口仅容器内回环监听，无宿主映射（最小暴露面）。

### 1.3 与 mcp-suite 的沿革

前身 mcp-suite（四站 MCP 统一网关）已退役（方案目录、`mcp-suite-build` 工作流、registry 条目已删，AGENTS 名册同步），由本方案 mcp-gw 取代，并继承其验证过的四站版本锁组合。

### 1.4 术语速查

| 术语 | 含义 |
|---|---|
| 配置唯一输入 | 运行时行为完全由一份 `mcp-gw.yaml` 决定，容器每次重建全量重初始化 |
| 通道 A / B | A = 本地挂载配置 `deploy/mcp-gw.yaml`；B = 备份仓快照拉取 |
| v3 配置 | `meta.schema_version="3.0"` 的统一配置结构（tests 内嵌 service/instance，无顶层测试段） |
| 快照 | 推送到备份仓的配置 yaml 副本，命名 `MCPGW-<主机短名>-<YYYYMMDD-HHMM>.yaml` |
| 三分区 | `tools/` 按 `runtime/`（运行时）、`ops/`（运维）、`build/`（构建期）分区管理（G-19） |

---

## 2 前置条件

### 2.1 宿主环境

| 项 | 要求 | 说明 |
|---|---|---|
| Docker + docker compose v2 | 必须 | `deploy-up.sh` 以 `docker compose --env-file … -f docker-compose.yml` 编排 |
| bash | 必须 | 部署外壳与全部 ops/build 脚本 |
| python3 + PyYAML | 必须 | 部署外壳读配置、校验器、渲染器、init-config 均依赖 |
| 出网 | 必须 | 拉取 ghcr.io 镜像；容器需可达四站站点；备份仓通道需可达 GitHub |

### 2.2 凭证（一律不入库）

| 用途 | 通道 | 说明 |
|---|---|---|
| 备份仓 token | `GH_TOKEN`/`GITHUB_TOKEN` env，或 `MCP_GW_TOKEN_FILE` 指向的 token 文件（默认 `~/.config/mcp-gw/backup.token`） | 仅 `--from-backup`、`--init-from-legacy` 与快照推送需要；token 文件建议 600 权限 |
| 站点凭证 | 写入 `deploy/mcp-gw.yaml` | gerrit：`base_url`/`username`/`http_password`（HTTP 密码，非登录密码）；atlassian：`jira_base_url`/`confluence_base_url`/`email`/`pat`；github：`base_url`/`pat`；jenkins：`base_url`/`username`/`api_token` |

### 2.3 端口

- 对外唯一端口 = `config.listen`（默认 **8888**）：部署前确认宿主未被占用（compose 映射 `"${MCP_GW_LISTEN}:8888"`）。
- 容器内实例端口自 **9101** 起（example 默认：gerrit 9101 / atlassian 9102 / github 9103 / jenkins 9104；校验器强制全局唯一），仅容器内回环监听。

### 2.4 旧容器与敏感物边界

- 宿主若仍运行已退役的 mcp-suite 容器，`deploy-up.sh` ② 阶段默认 `docker rm -f mcp-suite` 释放端口（`--skip-legacy-off` 可跳过）。
- 根 `.gitignore`（:92-97）拦截：`solutions/mcp-gw/deploy/**`（真实配置/快照/token，仅 `.gitkeep` 入库）与 `solutions/mcp-gw/common/` 不入库。

---

## 3 获取部署脚本

### 3.1 脚本随仓库分发

```bash
git clone https://github.com/zeek-zhao/ai-docker.git
cd ai-docker/solutions/mcp-gw
```

方案目录内关键脚本（tools 三分区口径，映射登记见 `tools/README.md`）：

| 脚本 | 分区 | 用途 |
|---|---|---|
| `deploy-up.sh` | 方案根 | 一键部署外壳（四阶段，见第 4 章） |
| `tools/build/validate-config.sh` | build | 配置校验（结构/端口路由冲突/占位符指纹） |
| `tools/ops/init-config.sh`（薄壳 → `init-config.py`） | ops | 交互生成 / `--from-legacy` 迁移 / `--from-backup` |
| `tools/ops/fetch-config.sh` | ops | 备份仓最新快照拉取 |
| `tools/ops/fetch-legacy.sh` | ops | 旧 mcp-suite 快照拉取（数据继承源） |
| `tools/ops/make-backup.sh` | ops | 快照推送备份仓 |
| `tools/ops/restore.sh` | ops | 统一还原入口 L1~L4（见 8.2） |
| `tools/runtime/render-config.py` | runtime | 配置 → Caddyfile + 实例配置 + supervisor 配置 |
| `tools/runtime/verify.sh`（薄壳 → `verify.py`） | runtime | 验证引擎（镜像内别名为 `verify`） |

### 3.2 镜像获取（默认无需本地构建）

- 默认镜像引用：`ghcr.io/zeek-zhao/mcp-gw:final`（`config.image` 为空时的默认值）。CI（`mcp-gw-build.yml`）每次构建推 `final-<UTC 时间戳>` tag，可按时间定位具体产物。
- 本地构建（可选）：
  - 单文件多阶段：`docker build solutions/mcp-gw/`（213 本地构建需显式传 `--build-arg USE_CN_MIRROR=1`；CI 默认官方源）；
  - 分层构建：`LAYER=all bash scripts/build.sh`（薄壳，委托共享引擎 `common/layered-image-build`，chain：base → runtime → 四站 → final；与单文件**双轨并存**，CI 切流待执行）。

---

## 4 一键部署（deploy-up.sh）

### 4.1 四阶段总览

| 阶段 | 动作 |
|---|---|
| ① 配置 | 探测本地 `deploy/mcp-gw.yaml`（validate 通过后询问使用）；或按通道拉取（见 4.2）；校验未通过时默认拒绝，显式确认才可强制使用 |
| ② 安装 | 下线旧 mcp-suite 容器（释放端口）→ 镜像解析（`config.image` > `MCP_GW_IMAGE` env > `ghcr.io/zeek-zhao/mcp-gw:final`）→ `docker pull` → `compose config` 校验 |
| ③ 启动 | `docker compose up -d`（唯一端口映射 + 配置单文件 ro 挂载 `/run/config/mcp-gw.yaml`）→ 轮询容器健康，最长约 150 秒（30 次 × 5 秒） |
| ④ 测试 | `docker exec mcp-gw verify /run/config/mcp-gw.yaml` 全量探测；任一 FAIL 则退出码 1，部署判未通过 |

容器 healthcheck 定义（`docker-compose.yml`）：`curl -skf https://127.0.0.1:8888/healthz`（http 方案回落明文），interval 30s / timeout 5s / retries 5 / start_period 40s。

### 4.2 命令形态与参数表

```bash
bash deploy-up.sh [--from-backup] [--init-from-legacy] [--yes] [--skip-legacy-off]
```

| 参数 | 作用 |
|---|---|
| （无参数） | 通道 A：使用本地 `deploy/mcp-gw.yaml`（不存在则退出并提示先走 init / fetch 通道） |
| `--from-backup` | 通道 B：备份仓 `config.backup.dir`（默认 `mcp-gw/`）最新 `MCPGW-<host>-*.yaml` 快照，validate 后询问使用 |
| `--init-from-legacy` | 数据继承：备份仓 `mcp/` 目录旧 `RSZ-*` 快照 → 迁移生成 v3 配置（需要备份仓 token） |
| `--yes` / `-y` | 非交互：询问全部按默认答案（校验通过的通道默认采用） |
| `--skip-legacy-off` | 跳过 ② 阶段下线旧 mcp-suite 容器 |

快照保留口径（BK-03）：目录型快照 `<子域>/<主机名>/<时间戳>`，`BK_KEEP` 默认 5 份滚动；同子域双主机名互不覆盖。yaml 配置快照的自动保留清理待执行（B-3 拍板：5 份 + weekly patrol，见 7.3）。

### 4.3 一次性命令模式（调试/CI 摸底通道）

容器入口 `entrypoint.sh` 支持一次性命令模式：`docker run --rm <镜像> <命令…>` 带参数时**直接 exec 该命令、跳过初始化**（CI 修复 461209b 引入）。CI test job 即以此模式做镜像冒烟：

```bash
docker run --rm <镜像> python3 /opt/mcp-gw/tools/runtime/render-config.py /opt/mcp-gw/config/mcp-gw.example.yaml /tmp/render
docker run --rm <镜像> python3 /opt/mcp-gw/tools/runtime/verify.py --help
```

注意区分：`docker exec` 进**在役容器**不经过入口脚本，直接执行 PATH 内命令（如 `verify`）；一次性命令模式只作用于 `docker run` 传参场景。

### 4.4 部署完成的判据

④ 阶段 verify 全绿后 `deploy-up.sh` 打印「✅ 部署完成：启动 + 测试全绿」，并建议推送快照（见 7.3）。**测试存在失败项时部署未通过**（退出码 1），不要带病交付。

---

## 5 配置详解（config 渲染链）

### 5.1 文件结构（schema 3.0，模板 `config/mcp-gw.example.yaml`）

层一 `meta`（系统维护，生成器回写）；层二 `config`（**用户唯一可编辑层**）。

| 段 | 必填 | 说明 |
|---|---|---|
| `meta.schema_version` | 是 | 恒为 `"3.0"`（校验器与渲染器双门禁） |
| `config.listen` | 是 | 对外端口（与 compose `MCP_GW_LISTEN` 映射联动） |
| `config.scheme` | 是 | `https`（Caddy tls internal 自签）/ `http` |
| `config.image` | 否 | 镜像引用；空 = `ghcr.io/zeek-zhao/mcp-gw:final` |
| `config.backup.{repo,dir,prefix}` | 是 | 备份仓三元组，默认 `zeek-zhao/backup` · `mcp-gw` · `MCPGW` |
| `config.services.<svc>.instances[]` | 是 | 每实例：凭证 + `endpoint{port,route,transport}` + `tests[]` |
| `config.services.<svc>.tests[]` | 否 | 服务级测试（对该服务全部实例执行） |

- `services` 白名单：`gerrit` / `atlassian` / `github` / `jenkins`，其他名字校验器拒绝。
- 版本锁（example 原注）：gerrit-mcp-server 1.0.8（依赖 mcp 1.30.0）、mcp-atlassian 0.23.1（0.x 升级需重新验证）、github-mcp-server v2.1.0（官方二进制，构建期 SHA256 校验）、jenkins-mcp-server 1.0.3。
- **tests 跟着服务走**：内嵌在 service / instance 条目内，不设顶层测试段（v3 与旧 2.0 的结构差异）。类型：`http`（`path` + `expect_status`/`expect_contains`）、`mcp`（`op` = `initialize`/`tools_list`/`tools_call` + `tool`/`args`）。

### 5.2 校验（渲染前唯一门禁）

```bash
bash tools/build/validate-config.sh deploy/mcp-gw.yaml
```

强制项：schema 门禁；`listen`/`scheme` 合法性；`backup` 三参非空；services 白名单与 instances 非空；`endpoint.port` 全局唯一 + `endpoint.route` 全局唯一 + `transport` 白名单（`streamable-http`/`sse`/`ws`/`stdio`）；tests 结构（type/path/expect/op/tool）；**占位符指纹**——值以 `<` 开头即 FAIL（example 骨架预期 7 项占位 FAIL，属正常现象；补全真实值后重跑至 PASS）。

### 5.3 渲染与加载链

```
mcp-gw.yaml ──validate──> render-config.py ──> /run/mcp-gw/rendered/
  instances/<service>-<id>/mcp.config.json   # launcher 契约（实例凭证在此）
  supervisor/conf.d/mcp.conf                 # Caddy + N 实例程序段
  caddy/Caddyfile                            # listen 端口 + 路由 + /healthz
```

容器入口 `entrypoint.sh` 固定链路：配置定位（挂载文件 > 备份仓拉取）→ `validate-config.sh` → `render-config.py` → `supervisord -n`。渲染目录在容器内 tmpfs（`/run`），凭证不落盘明文之外的通道。

实现要点（from-zero 需知的四个「非直觉」点）：
1. launcher 契约 env 名为 `MCP_SUITE_CONFIG`（沿用 sites/ 旧资产名，**不是笔误**；历史上错用 `MCP_GW_CONFIG` 曾致四站「统一配置文件不存在」）。
2. supergateway 各实例监听 `127.0.0.1:<endpoint.port>`，端点固定挂 `/mcp`；Caddy 把 `<route>`（及 `<route>/*`）改写到 `/mcp` 后反代。
3. Caddy 站点名固定 `{scheme}://127.0.0.1:<listen>, {scheme}://localhost:<listen>` 双名（裸 `:port` 无证书身份会 TLS internal 报错，双名签一张内部证书）；`admin off`。
4. `/healthz` 恒返回 `ok`（200）；未配置路径返回 404 `mcp-gw: unknown route`。

### 5.4 配置生成三通道

| 通道 | 命令 | 说明 |
|---|---|---|
| 交互生成 | `bash tools/ops/init-config.sh` | 逐项询问（host/ip/listen/scheme/backup/启用服务与实例/凭证）；端口自 9101 递增，路由默认 `/mcp/<svc>`（多实例 `/mcp/<svc>-<id>`）；自动生成默认探针 `tests=[{type: mcp, path: <route>, op: initialize}]`；写出 600 权限并自动跑 validate |
| 本地迁移 | `bash tools/ops/init-config.sh --from-legacy [--out <yaml>] <旧yaml>` | 旧 schema 2.0（services/endpoints 分离）→ v3；端口全局重排自洽（不复用旧值）；兼容旧 instances dict/list 双形态 |
| 备份仓迁移 | `bash tools/ops/init-config.sh --from-backup` | 先 `fetch-legacy.sh` 拉备份仓 `mcp/` 最新 `RSZ-*` 快照再迁移 |

---

## 6 部署后验证

### 6.1 容器健康

```bash
docker inspect mcp-gw --format '{{.State.Health.Status}}'   # 期望：healthy
docker ps --filter name=mcp-gw
```

### 6.2 网关自检与路由面

```bash
curl -sk https://127.0.0.1:8888/healthz        # 期望输出：ok（http 方案去掉 -k）
curl -sk https://127.0.0.1:8888/whatever       # 未配置路径：404 mcp-gw: unknown route（可作反向验证）
```

**管理页说明**：本方案没有管理页——Caddy `admin off`，唯一 HTTP 面就是业务路由 `/mcp/<route>` 与 `/healthz`。

### 6.3 全量测试（与部署④阶段同一命令，可随时重跑）

```bash
docker exec mcp-gw verify /run/config/mcp-gw.yaml
```

预期输出形态（docs/03 V7/V8 实测口径）：
- 首行 `[PASS] gateway/healthz —— status=200`（内置自检；`--probe-file` 单探针模式才跳过）；
- 每条配置探针一行 `[PASS] <service>/<id>.tests[i]`——`mcp initialize` 探针会显示 `serverInfo=…`（合法 serverInfo 且无 error 才算过；**防假绿**：initialize 响应含 error 即判 FAIL，曾借此发现 -32603 "MCP server process failed" 假绿）；
- 末行 `[verify] 汇总：PASS=N FAIL=0` 与「[verify] 结果：全部通过」；任一 FAIL → 列出失败项且退出码 1。

单探针定位模式：`verify.py --probe-file <probe.json>`（JSON 单对象或数组，项含 `{type,url,expect_status,expect_contains,op,tool,args}`）。

---

## 7 日常使用

### 7.1 端点面（给 MCP 客户端）

| 站点 | 端点（streamableHttp） |
|---|---|
| gerrit | `https://<宿主IP>:8888/mcp/gerrit` |
| atlassian | `https://<宿主IP>:8888/mcp/atlassian` |
| github | `https://<宿主IP>:8888/mcp/github` |
| jenkins | `https://<宿主IP>:8888/mcp/jenkins-site-a` |

路由以部署配置 `endpoint.route` 为准；多实例命名 `/mcp/<svc>-<id>`。https 方案为 tls internal 自签，客户端需跳过证书校验或信任内部 CA。边界备案（GAP-16）：网关路由层无鉴权，属局域网边界内取舍；**公网化前置条件 = 补网关门禁 + 重大变更评审**。

### 7.2 站点配置变更

修改 `deploy/mcp-gw.yaml`（或 `init-config` 重新生成）→ `bash tools/build/validate-config.sh` 校验 → 重跑 `bash deploy-up.sh`（容器重建即按新配置全量重初始化；配置不变则行为不变）。新增实例 = 在对应 `services.<svc>.instances[]` 追加条目（port/route 全局唯一）。

### 7.3 备份回写（快照推送）

推荐宿主仓内执行（token 走 `GH_TOKEN` 或 `MCP_GW_TOKEN_FILE`/`BK_TOKEN_FILE`；docs/03 2026-12-13 回填段实测回环通过：推送 commit 3fbfbd5 + 拉回服务集/探针数一致）：

```bash
bash tools/ops/make-backup.sh deploy/mcp-gw.yaml
```

行为：先 validate（未过拒绝推送）→ 推 `zeek-zhao/backup` 仓 `mcp-gw/` 目录 **main 分支**（分支显式 main，空串会 404）→ 快照名 `MCPGW-<meta.host>-<YYYYMMDD-HHMM>.yaml`；同名同 sha 覆盖探测由 backup-lib 处理。缺省 yaml 依次探测 `deploy/mcp-gw.yaml`、`deploy/config-from-backup.yaml`。

- `deploy-up.sh` ④ 全绿后的提示另给出容器内口径（`docker exec mcp-gw bash /opt/mcp-gw/tools/ops/make-backup.sh …`）；注意 compose 默认只透传 `MCP_GW_MODE`/`BACKUP_REPO` 两个 env，容器内执行需 `docker exec -e GH_TOKEN=…` 显式传入 token，且配置路径应传容器内挂载路径 `/run/config/mcp-gw.yaml`。
- 自动保留份数清理（B-3 拍板：5 份 + weekly patrol 定时快照）**实施待执行**，当前 yaml 快照无自动滚动删除。

### 7.4 从备份仓还原配置

```bash
bash tools/ops/fetch-config.sh --out deploy/config-from-backup.yaml   # 最新快照
bash tools/ops/fetch-config.sh --host <主机短名>                       # 指定主机前缀过滤
bash tools/ops/fetch-config.sh --file <本地yaml>                       # 本地文件入口（拷贝为 600）
```

拉回后必须 `validate-config.sh` 校验通过再使用（`deploy-up.sh --from-backup` 已内置该顺序）。

---

## 8 升级与回滚

### 8.1 升级（改镜像不改配置）

1. 确定新镜像引用：CI 产物 `ghcr.io/zeek-zhao/mcp-gw:final-<UTC 时间戳>`，或经 `config.image` / `MCP_GW_IMAGE` 指定。
2. `bash deploy-up.sh`（② pull 新镜像 → ③ 重建容器 → ④ verify 全绿收口）。配置不变行为不变；容器无状态，无数据迁移。
3. 版本锁提醒：gerrit 锁 mcp 1.x 系（1.30.0）；mcp-atlassian 0.x 升级需重新验证（example 原注）。

### 8.2 回滚

- **镜像回滚**：把镜像引用指回旧 tag（`final-<旧时间戳>`）→ 重跑 `deploy-up.sh`。
- **配置回滚**：`fetch-config.sh` 拉旧快照（或 `--file` 指定本地副本）→ 重跑 `deploy-up.sh`。
- **容器/栈级还原**（`tools/ops/restore.sh`，docs/15 §4 契约）：

```bash
bash tools/ops/restore.sh [L1|L2|L3|L4] [--dry-run] [--json] [--yes] [--config backup|fresh|<文件>]
```

| 等级 | 动作 |
|---|---|
| L1 | 重启服务容器（保留数据卷） |
| L2 | 原位重建（默认，保留数据卷） |
| L3 | 全栈重建（删除数据卷后重建，**破坏性**） |
| L4 | 从备份仓全新重建（**破坏性**） |

要点：`--dry-run` 只打印计划零变更；L3/L4 非交互必须 `--yes`（否则退出码 64）；还原前自动备份现配置至 `out/pre-restore-<ts>.yaml`；verify 未过自动回滚；flock 锁（`/run/devbox/restore.lock`，不可用回落 `/tmp`）防并发；退出码 0 成功 / 1 用法或前置失败 / 2 配置链全落空或校验失败 / 3 容器动作失败 / 4 verify 未过且回滚成功 / 5 回滚失败 / 6 锁冲突 / 64 非交互破坏级未确认 / 130 操作者中止。

状态口径（诚实）：restore.bats 11 用例离线全绿（docs/03 V12，2026-12-15）；T-16 在役验收（dry-run 留痕、退出码对照、docs/15 §4.9 回填）**待执行**，在役使用前建议先 `--dry-run` 预演。

---

## 9 故障排查

### 9.1 启动失败（容器反复重启 / healthy 起不来）

| 症状（日志关键词） | 根因与处置 |
|---|---|
| `FATAL: 无可用配置（挂载 … 或 BACKUP_REPO+token）` | 入口未找到配置：确认 `MCP_GW_CONFIG_FILE` 指向存在的文件且已挂载；或提供 `BACKUP_REPO`+token 通道 |
| `FATAL 未找到 common/backup-lib.sh（探测链：HERE/common、HERE/../common、HERE/../../common、/kit/common…）` | 旧镜像缺自包含 common/：按提示**重建/更换镜像**（CI 构建时已把仓根 `common/backup-lib.sh` 复制入上下文，镜像内自包含 `/opt/mcp-gw/common/`） |
| `FATAL 缺少备份仓 token` | 备份仓 token 未提供（fetch/make-backup 前置条件） |
| validate FAIL（占位符） | example 骨架属预期；把以 `<` 开头的占位值全部替换为真实值 |
| validate FAIL（端口/路由冲突） | `endpoint.port` 与 `endpoint.route` 全局唯一约束；多实例改端口（9101 起递增） |

### 9.2 历史教训速查（docs/03 排障记录，复现即对号）

- launcher 契约 env 名必须是 `MCP_SUITE_CONFIG`（错名 `MCP_GW_CONFIG` 曾致四站「统一配置文件不存在」）。
- 配置挂载文件需 644 可读（容器 USER 10001）。
- 实例端口全局唯一、自 9101 递增（迁移时全局重排，不复用旧端口值）。
- Caddy 站点必须双名（`127.0.0.1` + `localhost`），单 `:port` 名证书身份缺失。
- verify 对 initialize 响应含 error 判 FAIL（防 -32603 "MCP server process failed" 假绿）。
- make-backup 备份仓分支显式 `main`（空串会 404 → JSONDecodeError）。
- verify probe 单探针模式跳过内置自检（曾因自检在 probe 分支前执行而误报 gateway/healthz FAIL）。

### 9.3 三分区路径断裂教训（T-19/G-19）

`tools/` 曾由平铺改分区（`runtime/ops/build`），教训：迁移后引用未同步会在 CI 造出 **exit 127**（入口/Dockerfile/测试 job 仍引用旧平铺路径）。现有三重防护：

1. 入口/Dockerfile/CI 引用已全部对齐分区路径（CI 修复 fbad601：test job 改 `runtime/` 路径；461209b：一次性命令模式 + 镜像自包含 common/backup-lib.sh + 探测失败提示补重建指引）。
2. 回归防线 `tests/tools-path.bats`（TP1 入口引用 tools 路径实存 / TP2 Dockerfile verify 符号链接目标实存 / TP3 deploy-up 引用路径实存）。注意：该回归文件为独立文件，**未列入 `run-tests.sh` 的 bats 清单**，需单独执行：`bats tests/tools-path.bats`。
3. 探测失败信息自带重建指引（见 9.1 第 2 行）。

自查命令：容器内 `ls /opt/mcp-gw/tools/{runtime,ops,build}` 与宿主仓 `solutions/mcp-gw/tools/{runtime,ops,build}` 应存在同名脚本。

### 9.4 排障常用命令

```bash
docker logs mcp-gw --tail 100                                              # 入口初始化日志
docker exec mcp-gw verify --probe-file <probe.json>                        # 单探针定位
docker exec mcp-gw cat /run/mcp-gw/rendered/caddy/Caddyfile                # 查渲染路由
docker exec mcp-gw cat /run/mcp-gw/rendered/supervisor/conf.d/mcp.conf     # 查 supervisor 程序段
docker exec mcp-gw ls /var/log/mcp-gw/                                     # supervisor 日志（caddy / mcp-<svc>-<id>.log 与 .err.log）
```

---

## 10 需求项验收对照表（tests 实况）

测试入口 `tests/run-tests.sh`（纯本地离线：python 语法编译 + bats 5 文件共 **35 用例**；docs/03 V12：2026-12-15，213 宿主，35/35 绿）。

| 需求/能力项 | 覆盖测试（bats 文件 · 用例） | 实况 |
|---|---|---|
| 渲染正确性（实例目录 / Caddyfile 路由 / supervisor 配置、凭证入实例 JSON、https 带 tls internal） | config-gov.bats「render: …」3 用例 | 绿 |
| 校验门禁（占位符拦截 / 真实凭证 PASS / 端口冲突拦截） | config-gov.bats「validate: …」3 用例 | 绿 |
| 数据继承（旧 2.0 快照迁移 v3 且可过校验） | config-gov.bats「init --from-legacy: …」1 用例 | 绿 |
| 备份公共库（bk_pick_latest 时间戳序） | config-gov.bats「backup-lib: …」1 用例 | 绿 |
| 验证引擎 http 探针（PASS/FAIL 双向） | config-gov.bats「verify http 探针: …」2 用例 | 绿 |
| 入口/外壳脚本语法门禁 | config-gov.bats「入口与外壳脚本语法」1 用例 | 绿 |
| TS 零副本（无 Tailscale 调用点 + 结论登记可追溯） | ts-thinshell.bats 2 用例 | 绿 |
| 分层构建清单（七层结构 / 内部链成对 / ARG 对齐 / copy_entries 实存 / 引擎导出契约 / 全链离线哈希 / 上游哈希级联） | layered-schema.bats 7 用例 | 绿 |
| 统一还原契约（dry-run 零变更 / 非法等级 / 非交互 L3 拒绝 / 来源链落空 / 并发锁 / --json / 幂等 / 落位校验 / 卷语义 / 回滚语义 / 真实幂等） | restore.bats 11 用例 | 绿（离线） |
| 备份链（目录快照产出与 sha256sums / 校验与篡改检测 / 恢复回环 / 接线断言：分叉副本已删 + 三脚本探测链 + restore 钩子位） | backup-chain.bats 4 用例 | 绿 |
| 路径回归防线（防分区断裂 127） | tools-path.bats TP1/TP2/TP3 | 独立文件（未入 run-tests.sh 清单），可单独执行 |

在役验证矩阵对照（`docs/03-验证记录.md`）：V7 部署四阶段 PASS、V8 容器内全量 verify PASS（PASS=6 FAIL=0，healthz + 四站 mcp initialize）、V12 离线 35/35 PASS；V9 快照推送在役依赖由 2026-12-13 回填段实测覆盖（推送 commit 3fbfbd5、拉回一致）；V6 CI build+test PASS（run 49070676731）。CI 工作流现状：单文件 Dockerfile 直构推 `final-<UTC 时间戳>` tag + 测试门禁 + 一次性命令模式冒烟；分层构建切流待执行。

---

## 修订历史

| 版本 | 日期 | 作者 | 说明 |
|---|---|---|---|
| v1.0 | 2026-12-15 | zeek.zhao | 首版：from-zero 口径部署与使用手册（10 章模板）；取证基线 origin/main@2f66b32；覆盖四阶段部署、配置渲染链、验证清单、备份回写、还原分级、三分区断裂教训与 tests 实况对照 |
