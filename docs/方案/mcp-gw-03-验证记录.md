# 03 · mcp-gw 验证记录

> v23 整理注记（2026-12-15）：本件自顶层 docs/ 迁入 docs/方案/（原名保留，git mv 保历史）。

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。
> **v22 上收注记（2026-12-15）**：本文件自 solutions/mcp-gw/docs/03-验证记录.md 整体上收。内容未改写；文内相对路径引用待阶段二修订。

> v1.1 · 2026-12-13 · 记录人：AI 落地工程师（zeek.zhao）
> 原则（AGENTS.md §3.5）：仅记录已发生事实；未执行的写「待执行」并标注所属阶段。

## 1 验证矩阵

| # | 验证项 | 方法 | 结论 |
|---|---|---|---|
| V1 | 配置治理测试 11 用例 | `bash tests/run-tests.sh`（bats） | **11/11 ok**（2026-12-13 12:22，213 宿主） |
| V2 | 渲染冒烟（example） | render-config.py example → /tmp | PASS（4 实例 4 路由，tls internal） |
| V3 | 校验器占位拦截 | validate example（7 项占位 FAIL，预期） | PASS（exit 1） |
| V4 | 数据继承（旧快照迁移） | fetch-legacy（RSZ-ED-SVR146-20261212-2038）→ init --from-legacy → validate | **PASS**（4 站 5 路由，凭证完整） |
| V5 | 备份仓读取 | bk_list_dir mcp/（token 走本地 deploy/.backup-token，不入库） | PASS（快照清单可读） |
| V6 | CI build+test | GitHub Actions mcp-gw-build（feat/mcp-gw @a7432b6） | **PASS**（run 49070676731 @57b437b；触发白名单改造 C-701~C-705 归 T-07，见 docs/规范/10.4 §10） |
| V7 | 部署四阶段（含下线旧容器） | deploy-up.sh | **PASS**（回填依据 §3 既有记录，2026-12-14） |
| V8 | 容器内全量 verify | docker exec mcp-gw verify | **PASS**（回填依据 §3 既有记录，2026-12-14） |
| V9 | 快照推送 | tools/ops/make-backup.sh | 待执行（依赖 V7/V8 在役；离线工具链已由 backup-chain.bats 覆盖） |
| V10 | TS-03 零副本断言（ts-thinshell.bats） | `bash tests/run-tests.sh` | **PASS**（2026-12-15，213 宿主） |
| V11 | IMG-02 分层清单离线校验（layered-schema.bats 7 用例） | `bash tests/run-tests.sh` | **PASS**（2026-12-15，213 宿主；全量 20/20） |
| V12 | T-19 域 C：tools 三分区引用同步+备份链接 common/backup-lib.sh+backup-chain.bats 4 例（快照→校验和→恢复→钩子位）+restore.bats 接入入口 | `bash tests/run-tests.sh` | **PASS**（2026-12-15，213 宿主；全量 35/35 离线） |

## 2 排障记录（本地测试链）

| # | 问题 | 根因 | 处置 |
|---|---|---|---|
| 1 | 首轮 bats 挂起 | legacy fixture 缺失致 init 报错路径与 bats 管道交互 | 补 fixture；改单测诊断 |
| 2 | supervisor 断言失败 | 断言写的是旧版 launch-instance.sh 形态 | 断言对齐 `[program:mcp-<svc>-<id>]`+supergateway |
| 3 | validate 对 fixture 误 PASS | fixture pat 为 FAKE 串不在占位指纹内 | fixture 改 `<API token>` 占位形态 |
| 4 | validate NameError（seen_ports） | init 插入缩进层级错误（顶层误带 8 空格） | 修为顶层声明 |
| 5 | 端口冲突测试用例无冲突 | 单实例 fixture 改端口构不成冲突 | python 构造双实例同 port |
| 6 | verify probe 模式报 gateway/healthz FAIL | 自检在 probe 分支前执行 | probe 模式跳过内置自检 |
| 7 | probe 探针 404 | 上一轮超时 kill 遗留 http.server（cwd 已删） | 端口换 18133/18134 + teardown 清残留 |
| 8 | migrate 对 dict 形态实例崩溃 | 旧 2.0 instances 存在 dict/list 双形态 | migrate 兼容两形态 |
| 9 | push 报 Repository not found | 本地目录名 ai-docker-mcp ≠ 仓库名（真仓 ai-docker）+ 默认 token 越权 | 用备份仓 token 推 ai-docker 仓 |

## 3 CI 结果回填处

（待 V6 run 完成后回填：run id、build/test 结论、镜像 tag）

## 4 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-13 | 首版：V1–V5 已执行结论 + V6–V9 待执行占位 |
| v1.1 | 2026-12-15 | TS-03 摄入：登记 mcp-gw 无 TS 调用点 + 零业务逻辑副本断言（V10，ts-thinshell.bats） |
| v1.2 | 2026-12-15 | IMG-02 双接入：dockerfiles/ 七层拆分 + layered/ 清单与 verify + scripts/build.sh 薄壳（委托 common/layered-image-build）；V11 离线校验 7 用例 |
| v1.1 | 2026-12-15 | v23 整理：自顶层 docs/ 迁入 docs/方案/（原名保留），文首加迁移注记 |


## 2026-12-13 · 部署与备份链实测回填（V7/V8）

- **V7 部署全绿**：mcp-gw:local-12131233 容器 healthy；verify PASS=6 FAIL=0（healthz + 四站 mcp initialize 全部合法 serverInfo：gerrit/atlassian/github/jenkins-mcp-server，protocolVersion 2024-11-05）。部署链五修：配置挂载 644（容器 USER 10001）/迁移端口全局递增 9101+/Caddy 站点 https 双名（https://127.0.0.1:8888, https://localhost:8888）/launcher 契约 env MCP_SUITE_CONFIG（原 MCP_GW_CONFIG 错名致四站「统一配置文件不存在」）/verify initialize 响应含 error 判 FAIL（防假绿——曾出现 -32603 "MCP server process failed" 假绿）。
- **V8 备份链回环**：make-backup 推送 MCPGW-RSZ-ED-SVR146-20261213-1318.yaml → backup 仓 mcp-gw/（commit 3fbfbd5）；fetch-config 拉回 → 服务集一致（atlassian/gerrit/github/jenkins）+ 探针数一致（5）。修复：make-backup 分支参数显式 main（空串致 branches API 404 → curl -f 静默 → JSONDecodeError）。
- 遗留：V6（CI 构建）以 49070676731（57b437b）为准回填；7c24dba 的 run 49070605387 失败原因待其后的绿 run 覆盖后归档。

## 2026-12-15 · TS-03 摄入登记（mcp-gw 无 TS 调用点）

- **勘查**：solutions/mcp-gw/ 无 tailscale 目录；设备 API 指纹（create-node / find-device / remove-node / ts-cli / api.tailscale.com / /api/v2/device / controlplane.tailscale / login-server / tailscale up|set / tools/tailscale / common/ts）全域 grep 零命中；tailscale 字样仅 tools/lib/config-lib.sh 配置键渲染（node_name / api_key / ts_ipv4 / authkey → local-config.yaml），属配置 schema 非业务逻辑；develop/ 部署外壳同样零调用。
- **结论（无调用点登记）**：mcp-gw 不建 Tailscale 薄壳目录——纯 MCP 网关不消费 TS 设备 API，网络面由 devbox-ts sidecar 承担，建无调用点的死薄壳违反 AGENTS.md §3.5。薄壳样板：solutions/magpie-gw/tools/tailscale/（W0-TS 已完成）。「薄壳端到端」对本方案不适用；common/ts 引擎自身端到端由 common/tests 覆盖（W0-TS）。
- **断言**：tests/ts-thinshell.bats 2 用例（指纹零命中 + 登记可追溯），纳入 run-tests.sh；V10 矩阵行同步。

## 2026-12-15 · IMG-02 引擎双接入（mcp-gw 侧）

- **落位**：单文件 `Dockerfile` 保持不动（双轨并存，CI 切流前镜像产物不变）；新增 `dockerfiles/Dockerfile.{base,runtime,gerrit,atlassian,github,jenkins,final}`（与单文件逐段等价）+ `layered/config/layers.yaml`（version 2，chain base→runtime→四站→final，内容寻址 `<层>-<hash12>`）+ `layered/verify.sh`（引擎 verify 阶段委托）+ `scripts/build.sh`（薄壳：宿主私有 CA 注入后 exec 引擎 `build-layer.sh mcp-gw`）。
- **引擎契约**：站层镜像自身安装至 `/opt/mcp/<站>`（引擎 extra_from 经 docker cp 导出至 `ctx/plugins/<站>/`，mcp-suite 同款），final 以 `COPY plugins/<站>/` 聚合；内部链 from_layer/from_arg 全离线可哈希。
- **断言**：`tests/layered-schema.bats` 7 用例（结构/内部链成对/args↔ARG 对齐/copy_entries 实存/导出契约/全链离线哈希/gerrit→final 哈希级联）全绿；run-tests.sh 20/20（V11）。
- **真实构建**：待执行（需在役构建环境外网拉取与镜像推送；本宿 docker 26.1.0 可用，按 IMG-02 验收口径以离线 schema 校验为准，首跑时验证引擎 SKIP/verify/推送链路）。
- **CI 切流**：待执行（`.github/workflows/mcp-gw-build.yml` 现走单文件入口，切流属 CI 域改动，本链不动 CI）。
