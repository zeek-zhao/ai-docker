# 部署方案集（docs/部署方案集/）——体例说明与索引

> 文档编号：BD-DEPLOYSET-000 · 版本：v1.0 · 2026-12-16 · 维护人：zeek.zhao
> 状态：骨架与体例已定稿；五方案《部署方案》《测试方案》正文由 T-D2 批次填充。
> 依据：docs/tasks/方案集与完全重置方案-20261216.md（已确认，拍板 a/b②/c/d）。

## 1 定位与分工

1. 本目录承载「跨方案部署视角」文档：**怎么把五套方案一起装起来、谁依赖谁、
   端口/卷/凭证如何分配**。单方案「怎么用」仍归 `docs/使用手册/<方案ID>-使用手册.md`。
2. 两类文档互不顶替：手册改版不影响本目录事实；跨方案事实（端口矩阵、部署顺序、
   卷清单、凭证链）只允许在《部署拓扑与依赖总览》维护一份，各方案文档引用之。
3. 体例基准：`docs/规范/24-使用手册编写规范.md`（七章制）与 `docs/规范/00-文档管理规范.md`
   （ISO 条款编号、文末修订历史）。

## 2 三件套体例

每个方案一个子目录，固定三件：

```
docs/部署方案集/<方案ID>/
├── 部署方案.md     # 七章仿手册（见 §2.1）
├── 测试方案.md     # svc L1/L2 + /selftest 页 + e2e 场景映射（见 §2.2）
└── reports/        # 部署报告归档件（部署报告-<时间戳>.md；入库仅人工归档）
```

### 2.1 《部署方案》七章结构

| 章 | 章名 | 内容要求 |
|---|---|---|
| 1 | 目标与产出 | 本方案装完得到什么：容器清单、端口、数据面（bind/卷）、资源要求 |
| 2 | 前置条件 | 宿主要求（/dev/net/tun、端口空闲清单）、依赖栈与检查命令、凭证就绪清单 |
| 3 | 一键部署（交互问卷） | 套件镜像 `deploy-suite:kit` 标准调用（`docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work … deploy-suite:kit --scheme <ID>`，见 §6）交互问卷逐项讲解 + 默认值说明（v28 起只保留交互式一键部署；DEPLOY_* env 注入不入用户文档） |
| 4 | 部署后验证 | verify 用法、浏览器访问点逐项、svc status/test 门槛、健康探针预期 |
| 5 | 回滚与拆除 | `--rollback` 口径、compose down --volumes 影响面、卷/bind 清除清单（引用总览矩阵） |
| 6 | 故障排查 | 常见错误→现象→处置；深度条目链接 `docs/问题/` |

### 2.2 《测试方案》结构

1. **svc L1/L2 用例表**：服务清单（services.yaml 派生面，源 `deploy/svc.d/`）×
   分级用例（L1 冒烟/L2 深检）× 预期输出；与 `svc test --level` 退出码契约（0/1/2/3）对齐。
2. **/selftest 页说明**（有网关形态）：首轮自检落位 `<部署目录>/selftest/results.json`，
   页面 30s 自动刷新；判读口径。
3. **e2e 场景映射**：本方案在真机重部署流程（方案 §4 R6/R7）中的验证点映射。

## 3 五方案索引

| 方案 ID | 子目录 | 容器形态（实勘 2026-12-16） | 宿主端口（实勘） | 文档 |
|---|---|---|---|---|
| devbox-gw | `devbox-gw/` | 单容器网关（tailscaled+Caddy+gw-render，standalone） | 8000（SSH 随机发布） | 使用手册 + 部署方案 + 测试方案 |
| devbox-ssh | `devbox-ssh/` | 单容器基座（Caddy 页面+sshd+ttyd+filebrowser） | 8001 + 2222→22 | 同构三件套 |
| devbox-dsh | `devbox-dsh/` | 栈内两容器 sidecar（ts 持栈 + dsh 主容器共享 netns）；真机未部署 | 部署时避让实定 | 同构三件套 |
| magpie-gw | `magpie-gw/` | 两容器栈（网关容器复用 devbox-gw 镜像 + magpie 应用容器） | 8443（应用容器不发布） | 同构三件套 |
| mcp-gw | `mcp-gw/` | 单容器四站 MCP 统一网关（多实例问卷） | 8888 | 同构三件套 |

跨方案拓扑、部署顺序、端口/卷矩阵、凭证链的唯一事实源：
[《部署拓扑与依赖总览》](./部署拓扑与依赖总览.md)。

## 4 部署报告与归档规则（拍板 d）

### 4.1 自动生成（install.sh 侧）

1. install.sh 成功后自动写 `<DEPLOY_DIR>/reports/部署报告-<YYYYMMDD-HHMMSS>.md`
   （实现：installer-lib `ins_write_report` 渲染 `reports/deploy-report.md.tmpl`，
   方案级可覆盖模板；**该函数属 T-D3 批次，待落地，当前仓内尚未实现**）。
2. 报告生成在部署目录，仓库不自动写入。

### 4.2 归档入库（验收流程侧）

1. 归档动作是**人工/验收流程**：验收通过后把 `<DEPLOY_DIR>/reports/` 下最终报告
   复制进 `docs/部署方案集/<方案ID>/reports/` 提交入库。
2. 仓库侧只收归档件，任何工具不得在构建/CI 中自动写本目录。
3. 归档件命名沿用生成名：`部署报告-<YYYYMMDD-HHMMSS>.md`；同方案多份按时间戳并存。

### 4.3 报告模板字段说明

| 字段 | 说明 |
|---|---|
| 时间 | 部署起止时间（ISO 8601） |
| 方案 | 方案 ID + 问卷 schema 版本 |
| 镜像 digest | 各容器镜像 repo:tag 与 digest（内容寻址 tag 如 `ts-20261216-1058`） |
| 问卷摘要 | 问卷生效值清单；**凭证字段只记「已提供/自动生成」，值脱敏** |
| 各步结果 | installer 步骤（derive→render→up→钩子）逐步通过/失败 |
| 容器状态表 | docker ps 同口径：容器名/镜像/状态（healthy）/端口发布 |
| 验证清单结果 | 部署方案部署后验证章验证清单逐项结果 + selftest results.json 摘要；另含「各服务使用方式」章（v28 起） |
| 告警与遗留 | 非致命告警、跳过项、遗留事项（含 <待实勘> 转正记录） |

## 5 与其他文档的关系

| 文档 | 关系 |
|---|---|
| `docs/使用手册/<方案ID>-使用手册.md` | 单方案使用视角；本目录第 3 章问卷讲解与手册第 2/3 章同源（questions.yaml 逐字一致） |
| `docs/部署方案集/部署拓扑与依赖总览.md` | 跨方案唯一事实源；本目录各文档引用它，不复制矩阵 |
| `docs/规范/24-使用手册编写规范.md` | 七章体例来源；svc 章模板要求（§5.1）同样约束《部署方案》第 5 章 |
| `docs/tasks/方案集与完全重置方案-20261216.md` | 本目录立项与拍板记录（a/b②/c/d） |

## 6 交付形态：deploy-suite:kit 单镜像套件（v27 T-S4）

五方案一键部署统一交付为**单一部署套件镜像** `ghcr.io/<owner>/deploy-suite:kit`（决议 A1）：宿主零克隆、安装器统一、依赖顺序内建，`docker run` 一条命令完成「选方案 → 问卷 → 部署 → 报告落盘」。

### 6.1 内容清单（镜像内）

| 层 | 内容 |
|---|---|
| 基础 | ubuntu:24.04 + bash + python3(+pyyaml) + docker-cli + docker-compose 插件 + openssh-client + iproute2（ss 端口探测）+ tini |
| 安装器 | `common/deploy/{install.sh,installer-lib.sh,templates/}`（CMD＝install.sh 交互选单；`--scheme <ID>`／`--list`／`--help` 直传） |
| 方案包 | `solutions/<ID>/deploy/` ×5（questions.yaml / templates / gen-config.py / svc.d）+ 各方案 verify 脚本 |
| svc 框架 | svc bin/lib + 五方案 svc.d 插件（部署后运维入口） |
| TS 工具 | `common/ts/`（ts-cli + 七脚本；ts_token 不进镜像，经 `-v …:/run/secrets/ts_token:ro` 注入） |
| CI | `deploy-suite-build.yml`（paths 触发 + 周巡 + 手动；构建后容器内自检＝`--list` 五方案 + questions.yaml 可解析；GC 保留 3） |

> 镜像与 CI 工作流由《方案-部署套件镜像与交互测试-20261216》T-S2 批次交付（Dockerfile.suite / deploy-suite-build.yml），本目录文档按最终形态口径先行同步。

### 6.2 标准调用命令（契约 §1 逐字）

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work [-v <宿主>/.secrets/ts_token:/run/secrets/ts_token:ro] ghcr.io/zeek-zhao/deploy-suite:kit [--scheme <ID>]
```

各方案《部署方案》§3 与《使用手册》安装章的命令均由本行逐字具体化（`--scheme <ID>` 选定方案）；启动行为锚点（`/work` 强制挂载、HOST_WORK 三级探测零传参、端口占用检测占用重问／`--force-port`、`部署完成` 摘要与 `reports/部署报告-<时间戳>.md` 自动落盘）以《docs/tasks/套件接口契约-20261216.md》§2 为准。

### 6.3 与旧形态的对照

旧「每方案各自 kit 镜像」形态（devbox-ssh:kit（v21）、magpie-gw-deploy-kit（v20）、mcp-gw:kit（幽灵 tag）等）**已退役**（决议 A1＋§3 删除清单：直接删除，不保留；git 历史可追溯），由本单镜像套件取代；本目录各文档一律只描述新形态。

## 7 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-16 | 首版：三件套体例、五方案索引、报告归档规则与模板字段（T-D1） |
| v1.1 | 2026-12-16 | T-S4：新增 §6 交付形态章（deploy-suite:kit 单镜像：内容清单／标准调用命令＝契约 §1 逐字／旧每方案 kit 形态已退役一句带过）；原修订历史顺延为 §7 |
| v1.2 | 2026-12-17 | v28：§2.1 删「非交互部署」章要求（v28 起用户文档只保留交互式一键部署，DEPLOY_* env 注入不入用户文档），后续章号递减；部署报告字段补「各服务使用方式」章；问卷摘要表述去 DEPLOY_* 前缀 |
