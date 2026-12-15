# devbox-gw 方案总览

> v23 整理注记（2026-12-15）：本件自顶层 docs/ 由 devbox-gw-01-方案 更名迁入 devbox-gw-01-方案.md（git mv 保历史）。

> 定位：本件为方案「理想态」（只写理想方案）；现实与方案的出入登记于 docs/方案/devbox-gw-02-现实差异.md（v23 新建）。

> 文档编号：DEVBOX-TS-01 · 版本：v1.2 · 日期：2026-12-15 · 作者：zeek.zhao（AI 执行） · 状态：v22 上收改版（自方案 README/使用手册提炼精简）

## 1 范围与定位

本方案为 **Tailscale sidecar 镜像**（devbox-gw）：以 sidecar 形态承载 Tailscale 私网接入，与主容器共享 netns。两种写法：

| 写法 | 形态 | 说明 |
|---|---|---|
| 甲 | `solutions/devbox-gw/docker-compose.yml` | 独立部署样例（**非宿主编排事实源**，形态声明 GAP-05，2026-12-15；编排统一随 REQ-004 拍板） |
| 乙 | 主容器 `devbox-dsh` 的 docker-compose.yml | 宿主栈事实源写法：主容器以 `network_mode: "service:devbox-gw"` 挂接 ts 容器；端口发布在 ts 侧（WEB_PORT 默认 8000、SSH_PORT 2222→22）；ts 侧现用官方 tailscale nightly 副本镜像 + NET_ADMIN + /dev/net/tun + TS_USERSPACE=false + tailscale-state 卷 |

上游镜像链：FROM devbox:ssh（layered layers.yaml `from_external` / SSH_IMAGE_REF，digest 固定）。

## 2 目录结构与镜像内容

- `ts-serve.json`（+ example）：serve 配置文件轨（443 → 127.0.0.1:8000、AllowFunnel false）。
- `ts-entrypoint.sh`：容器入口（ENTRYPOINT）。
- `env.example`、`docker-compose.yml`、`Dockerfile.gw`。
- `ts-entrypoint.d/`：检测钩子（文件轨失效时 CLI 轨兜底）。
- `layered/`：staging `common-ts` + credentials（不入库）。
- `build.sh`：薄壳，委托 `common/layered-image-build`（LAYER=ts bash scripts/build.sh）。
- `tools/runtime/`：ts-cleanup / ts-extract-hosts（薄壳转发 /opt/devbox/common/ts/）。
- `tests/`：镜像内 bats。

镜像内容边界：tailscale 1.106.4 stable 二进制（下载 4 次重试）、ts-entrypoint.sh 入口、/opt/devbox/ts/config/ts-serve.json、ts-cleanup、common/ts 工具链 8 件、credentials.sh；上游 ssh 层边界保留（entrypoint.sh / auth-gate / 检测钩子）。主容器侧真钩子 = devbox-dsh 的 entrypoint.d/70-tailscale.sh 等（100.x → MagicDNS PTR → 写 /run/devbox/dsh/ts-hosts）。

## 3 构建与 CI

- 构建：`LAYER=ts bash solutions/devbox-gw/build.sh`；staging 组装 common/ts 10 件 + credentials.sh；产出内容寻址 tag `devbox-gw:ts-<hash12>`（实测 ts-937a612dc7f8）；ENV PATH=/opt/devbox/common/ts。
- 遗留登记：真实 docker 构建与 hadolint 门禁待 CI 接入；devbox-gw-build.yml paths 过滤未含 common/ts/**（上游变更不触发 ts 构建，待补）。

## 4 凭证注入链（KEY-03）

- **TS_AUTHKEY** 三级回退：环境变量 → `TS_AUTHKEY_FILE` → `~/.config/devbox/tailscale-authkey`。
- **API Key** 归一名 `cred_ts_api_key`（TS_API_KEY → TS_API_KEY_FILE → KEY_FILE 兜底）；`tests/ts-credentials.bats` 9 用例，含 secret-scan。

## 5 serve 双轨（GAP-06）

（v23 整理：本节原「serve 双轨现状」内容已拆出至 devbox-gw-02-现实差异.md §1 D-01，本件只留指引；单轨化裁决随镜像升版统一处理。）

## 6 测试与验证

29 用例全绿：ts-common 9 / ts-entry 4 / ts-credentials 9 / ts-lan 7（TL2–TL7 环境性 SKIP，镜像/CI 仅跑 TL1）；ts-lan.bats 自 devbox-dsh 迁入（GAP-02，e5cb647）。验证记录：docs/方案/devbox-dsh-03-验证记录.md。

## 7 差距与文档索引

| 条目 | 状态 |
|---|---|
| GAP-01 渲染函数迁移（自 devbox-ssh gen-homepage-yaml / gen-services-md；宿主 70-tailscale.sh 直调，T-19 域） | 待办（docs/GAP/GAP-005-devbox-gw-差距与待办.md） |
| GAP-05 compose 形态统一 | 待 REQ-004 拍板（原 GAP-REQ-005，v22 改号） |
| GAP-08 方案内 docs 族 | 已按 v22 上收决策落定（本文件与 docs/使用手册/ 即终态） |
| GAP-02 ts-lan 迁移 | 已完成 |
| 使用手册 | docs/使用手册/devbox-gw-使用手册.md |
| 变更记录 | 方案 README §修订历史（README 本体保留于方案目录） |

## 8 svc 服务管理框架（v24 · 决议 D · SV-3）

> 事实源：`common/deploy/svc`（入口）、`common/deploy/svc-lib.sh`（公共库，落位 `bin/lib.sh`）、`common/deploy/gen-services.py`（派生器）、`solutions/devbox-gw/deploy/svc.d/gateway.sh`（本方案插件）。本节记 v24 共用框架与本方案差异点；mcp-gw 等其余方案沿用同一框架（差异各记其方案文档）。

- **入口与落位**：安装完成时部署目录内落位 `bin/svc` 唯一入口（755）+ `bin/lib.sh` 公共库 + `bin/selftest-lib.sh` 自检引擎（§9）+ `bin/svc.d/` 插件目录（方案 `deploy/svc.d/*.sh` 拷贝落位）。
- **动作矩阵**：`svc <服务名|all> <动作> [选项]`——deploy / undeploy（危险动作需 `--yes`）/ status / test（`--level L1|L2|all` 透传自检引擎）/ logs（`--tail N`，默认 -f 可 `--no-follow`）/ help；upgrade / rollback 为占位（rc=3），实际升级回滚走安装器重跑（svc upgrade（SV-4）深度接线，本节不写死细节）。`svc all` 时栈级动作（deploy/undeploy/logs/help/upgrade/rollback）整栈一次，status/test 逐服务汇总执行。
- **服务清单 services.yaml**：安装时 gen-services.py 自 compose.tmpl + questions.yaml（经 .env 生效值优先）派生 `<部署目录>/services.yaml`（meta.generator 标注派生源，**勿手改**，重跑安装器再生成）；条目字段 container（容器名）/ compose（compose 服务名）/ port / level / help / tests[] / instances[]（id·port·route·tests）；svc 面向用户的服务名由 compose 名映射（gw→gateway、mcp-gw→mcpgw），插件专属服务（不在 services.yaml）由 svc.d 插件全权管理。
- **插件机制**：`bin/svc.d/<服务名>.sh` 内定义 `svc_<动作>` 函数即覆盖默认实现；`svc_help_text` 提供插件正文（`svc help <服务名>` 拼接 services.yaml 条目 + 插件正文）。退出码契约：0 成功 / 1 动作失败 / 2 用法或未知服务或动作 / 3 占位动作未接线。
- **container_name 契约**：svc 与自检的容器解析按 services.yaml container 字段 → compose.yml container_name（本方案网关容器固定名 devbox-gw，v22-GW D2 命名契约沿用，互斥检测同源）；compose 项目名取 SVC_PROJECT > services.yaml meta.project > 部署目录名。
- **本方案插件差异点（gateway.sh）**：
  - help 正文：网关三进程（caddy + gw-render + gw-reload，supervisor 托管）、健康面 /healthz（本机与 TS 侧均应 200）、proxies.yaml 路由表 → gw-render 渲染 Caddyfile → gw-reload 守护轮询 reload 无中断生效、/selftest 状态页（§9）、sidecar（默认，共享上游 netns）/ standalone（独立发布）双模式。
  - status 覆盖：默认 compose ps 口径之上加容器内 /healthz 双检（200 通过；无响应提示 gw-render 未完成首渲并 rc=1）。
  - test 覆盖：默认自检 + reload 联动提示——测试通过即配置渲染一致；如刚改过 proxies.yaml，提示执行 `docker exec <gw容器> /usr/local/bin/gw-reload.sh --once` 立即收敛。

## 9 /selftest 状态页（v24 SV-2 · 决议 B）

- **首轮自检**：install.sh 完成时自动跑两级自检（`common/deploy/selftest-lib.sh`），结果写 `<部署目录>/selftest/results.json`（顶层 timestamp/host/level/cases 九键条目/summary 四键；tmp+replace 原子写）；首轮失败仅显著告警不阻断部署完成态。
- **状态页落位与访问**：方案 deploy/templates 带 selftest.html.tmpl 时，安装器同时落位 `<部署目录>/selftest/index.html`；本方案（网关）在位时浏览器访问 `https://<host>:<WEB_PORT>/selftest`（Caddy 路由，30s 自动刷新读 results.json）；无网关形态以终端表格 + JSON 原文为准。
- **分级语义**：L1 = 容器内 127.0.0.1 口径直探；L2 = 经网关路由探针（L1 全过才跑 L2，L1 失败 L2 整级记 SKIP 且 rc=1）；单服务单级口径 `cd <部署目录> && bin/svc gateway test --level L1`。
- **复跑与升级联动**：`svc gateway test` 随时复跑；svc upgrade（SV-4）后的自动复检与横幅提示属 SV-4 范围，本节不展开。

## 10 修订历史

| 版本 | 日期 | 作者 | 说明 |
|---|---|---|---|
| v1.1 | 2026-12-15 | zeek.zhao | v22 上收改版：自 README/使用手册提炼精简为方案总览（docs/规范/16 §10 G-07 README v1.0 为素材底版） |
| v1.0 | 2026-12-15 | zeek.zhao | README 首版（G-07 交付） |
| v1.2 | 2026-12-15 | zeek.zhao | v23 整理：自顶层 docs/ 更名迁入 docs/方案/（原 01-方案总览 → 01-方案），加「理想态」定位行 |
| v1.3 | 2026-12-16 | zeek.zhao | v24 SV-5 落档：新增 §8 svc 服务管理框架（入口/动作矩阵/services.yaml 派生/插件机制/container_name 契约/gateway 插件差异点）与 §9 /selftest 状态页章；原 §8 修订历史顺延 §10 |
