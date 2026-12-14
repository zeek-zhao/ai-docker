# 执行记录 · W1-GW（网关域实施链）

> 记录人：w1-gw（方案落地工程师）· 分支 `feat/plan-gw`（worktree `ai-docker-main-wt-gw`）
> 纪律：每任务一 commit，三件套（实现 + 测试断言 + 执行记录）同 commit；真实密钥零出现；
> 未执行的动作写「待执行」（AGENTS.md §3.5）。

## TS-03 · mcp-gw 侧 Tailscale 薄壳接入勘查（2026-12-15）

### 勘查过程

1. `solutions/mcp-gw/` 无 `tailscale/` 目录（`ls` 核对）。
2. 调用点排查：`grep -rniE 'create-node|find-device|remove-node|ts-cli|tailscale up|tailscale set|api\.tailscale\.com|/api/v2/device|controlplane\.tailscale|login-server|tools/tailscale|common/ts' solutions/mcp-gw/` → **零命中**；
   `tailscale` 字样仅命中 `tools/lib/config-lib.sh` 的配置键渲染（`tailscale.node_name` / `api_key` / `ts_ipv4` / `authkey` → `local-config.yaml`），属配置 schema，非 TS 业务逻辑。
3. 消费面排查：`develop/` 部署外壳同样零命中（无 ts-cli / common/ts 引用）→ mcp-gw 部署链不消费 TS 设备 API。

### 结论（登记）

**mcp-gw 无 TS 调用点，不建薄壳目录**——按任务书「勘查其 ts 调用点接入薄壳或登记『无调用点』结论」取登记路径。
理由：mcp-gw 为纯 MCP 网关（四站 supergateway 聚合），网络面由 devbox-ts sidecar 承担；
建无调用点的死薄壳违反 AGENTS.md §3.5 诚实性。薄壳样板见 `solutions/magpie-gw/tools/tailscale/`（W0-TS 已完成）。

### 三件套

- 实现：本登记 + `solutions/mcp-gw/docs/03-验证记录.md` V10 行与 TS-03 节。
- 测试断言：`solutions/mcp-gw/tests/ts-thinshell.bats` 2 用例（设备 API 指纹零命中；结论登记可追溯），纳入 `tests/run-tests.sh`。
- 执行记录：本节。
- 「薄壳调用端到端（mock env）」：对本方案**不适用**（无调用点即无薄壳可跑）；common/ts 引擎自身端到端由 W0-TS 覆盖（`common/tests/`）。

## IMG-02 · 分层构建引擎双接入（mcp-gw + magpie-gw，2026-12-15）

### 前提核对

- 拍板：2026-12-15 两网关都接入 `common/layered-image-build`（IMG-02 双接入）。
- 引擎离线能力：`hash.sh <方案ID> <层名>`（按引擎自身位置定位清单）；`layered_state_set <key> <value>`（key=`<层>_hash`，落 `layered/state/layers.json`）；内部链 from_layer/from_arg、本方案层 extra_from 均离线可哈希；external_digest 仅 from_external/外部 extra_from 触发——两清单均已避开（magpie 上游用 args 摘要钉定，devbox-ssh app 同款）。

### mcp-gw 侧（七层内部链 base→runtime→四站→final）

- 拆分：`dockerfiles/Dockerfile.{base,runtime,gerrit,atlassian,github,jenkins,final}`，与单文件逐段等价；站层镜像自身安装至 `/opt/mcp/<站>`（引擎 docker cp 导出 → `ctx/plugins/<站>/`，mcp-suite 同款）；final `COPY plugins/<站>/` 聚合。
- 清单：`layered/config/layers.yaml`（version 2，版本参数与单文件版一致）。
- 入口/验证：`scripts/build.sh` 薄壳（宿主私有 CA 注入 + exec 引擎）、`layered/verify.sh` 逐层探针。

### magpie-gw 侧（plugins→final）

- 拆分：`dockerfiles/Dockerfile.plugins`（官方版本兼容插件清单+npm 安装 → `/opt/mcp/plugins`）+ `Dockerfile.final`（上游摘要钉定 `sha256:eb85f74c…`=mirrors.lock upstream_digest 0.1.5951 + 烘焙段）。
- 清单：`layered/config/layers.yaml`；`MAGPIE_VER=0.1.5951` 与 mirrors.lock official_version 对齐；容器内不再自解析版本（匿名 GitHub API 限流教训固化）。

### 断言（离线，213 宿主）

- `solutions/mcp-gw/tests/layered-schema.bats` 7 用例全绿（结构/内部链成对/args↔ARG/copy_entries 实存/引擎导出契约/全链离线哈希/gerrit→final 级联）；run-tests.sh **20/20**。
- `solutions/magpie-gw/tests/layered-schema.bats` 7 用例全绿（结构无 from_layer/上游摘要钉定格式/args↔ARG/copy_entries/导出契约/全链离线哈希/plugins→final 级联）。
- 引擎本体零改动；`.gitignore` 豁免 `layered/state/`（运行态哈希表不入库）。

### 登记与遗留（待执行）

1. 单文件 Dockerfile 双轨保留至 CI 切流；`mcp-gw-build.yml` / `magpie-gw-build.yml` 现走单文件入口，切流属 CI 域改动（本链不动 CI）。
2. 真实 docker 构建+verify+SKIP 命中：待执行（需在役构建环境外网拉取与推送；按 IMG-02 验收口径以离线 schema 校验为准）。
3. magpie `NODE_IMAGE`（node:22-bookworm-slim）浮动 tag 待 digest 钉定（现与单文件版行为一致）。
4. 本仓既有失败（HEAD 即失败、非本次引入；git status 核实 magpie-gw 侧无已跟踪文件改动）：`solutions/magpie-gw/tests/backup.bats` 1–8/10（方案侧 backup-lib.sh 分叉副本「[FATAL] backup-lib.sh 加载异常」——BK-01 收敛对象）、`solutions/magpie-gw/tests/render.bats` 37/38（state_get2/strip_q 单元断言失败——DOM-04/05 差距评估时处置）。

### 三件套

- 实现：两方案 `dockerfiles/` + `layered/{config/layers.yaml,verify.sh,.gitignore}` + `scripts/build.sh`。
- 测试断言：两方案 `tests/layered-schema.bats`（7+7）；mcp-gw `run-tests.sh` 纳入。
- 执行记录：本节 + `solutions/mcp-gw/docs/03-验证记录.md`（V11/v1.2/日期节）+ `solutions/magpie-gw/docs/过程记录.md`（2026-12-15 节）。

---

## DOM-04：magpie-gw 差距整改域 C+域 D 文档组（T-19 G-14~G-17 + GAP-REQ-002 E 批）

日期：2026-12-15 ｜ 范围：solutions/magpie-gw/**、docs/16 §10、docs/GAP-REQ-002、docs/19

### 实现

1. **G-14 入口注入红线**：`tests/run-tests.sh` 注入 `ROOT`+`SKIP_LIVE=1` 开关；render/live/patch/compose/backup/restore 六套 bats 改 `${ROOT:-…}` 兜底（`BATS_TEST_FILENAME` 判据零命中）；tailscale 在役联调套件 run-tests.sh 增加无 `.dev.vars` 离线整体 skip（与主套 SKIP_LIVE 口径对齐）。
2. **G-15 tools 三分区**：git mv `tools/runtime/`（gen-help/quality-check/redeploy-gw/test-mcp/test-models/verify.sh←verify-gw.sh 更名）+ `tools/ops/`（fetch-config/make-backup/restore/validate-backup-config）+ 原 build/、tailscale/ 保持；`tools/README.md` 分区清单+更名映射+历史豁免声明；引用面一次清零（deploy-up.sh、install.sh、脚本自引用、README、docs 三散页过程记录豁免、bats 路径）。
3. **移动层自定位修复**（G-15 衍生回归，全部修复并验证）：restore.sh:46、gen-help.sh:11、redeploy-gw.sh:17、verify.sh:14、make-backup.sh:10、fetch-config.sh:24 的 `cd "$(dirname "$0")/.."` 加层为 `/../..`；redeploy-gw.sh:108-110、gen-help.sh:19、quality-check.sh:10、fetch-config.sh:17、make-backup.sh:45 的 common 库探测链改为 3 级（kit 部署形态）+4 级（仓内形态 tools/runtime→仓根）双路径；test-mcp/test-models STATE 相对路径加层。
4. **BK-01 前置收敛（magpie 侧备份链直引 common）**：fetch-config/make-backup 的 `bk_token_resolve`（分叉版函数名）校验/调用改 `bk_token`（common/backup-lib.sh:74）；make-backup `v()` 升级为真正的「段.键」解析（awk 顶层段内键行+平铺兜底，兼容旧快照）；`help-password.local` mkdir 路径错位修复；gen-help GEN_DIR 解析链修复（--config 模式落 `deploy/generated`，与 compose HELP_MOUNT 一致；chmod 与写入目录同源）。backup.bats 6 例复活全绿。
5. **G-16 docs 编号化**：新建 `docs/01-方案总览.md`（范围/端口口径/:80 下线/一份化/三分区/IMG-02 引擎接入/文档族索引/术语/修订历史）+ `docs/04-变更记录.md`（里程碑回溯 v20-P2→T-19、拍板与外部依赖登记）；散页保留原名，归位排引用面批次。
6. **E 批（GAP-REQ-002 可执行条目逐条落地）**：E-1 模板 `deploy/config.yaml.example` 新 schema（deploy./credentials. 段+gateway_key_usage+退役键注记）；E-2 compose:7 注释同步 :80 下线；E-4 upgrade-strategy.md 失效边界标注框；E-9 两处头注 token 链补 `cfg_get deploy.gh_token`；E-10 一份化口径四处统一；E-12 头注 v5；E-13 docs/19 usage Key 括注（kit values 名≠magpie env 名）。
7. **跳过登记**（非本链归属，GAP 表状态列维持原状）：E-8（需求方评估）、E-11（T-16 在途）、E-14/E-15（T-07/T-08 CI 域）、G-17 物理收敛（K-1/D-2 拍板）、K-1 回填（T-04）、D-1~D-4（T-13/T-16）。

### 测试断言

- `SKIP_LIVE=1 bats tests/*.bats`：**61/61 全绿**（含 backup 6 例复活、restore 19 例、render/live/patch/compose、layered-schema 7 例）。
- 新增 `tests/tools-layout.bats` 10 例：G-15 三分区/更名映射/无平铺 sh、G-16 编号族、E-1/2/4/9/10/12/13 各一例——全绿。
- tailscale 在役联调套件：离线环境 skip（0 fail）；在役环境需 .dev.vars 原样可跑。
- `bash -n` 全部 tools/*.sh 语法通过；mcp-gw 套 31/31 复核无波及。

### 执行记录

- 整改台账回填：docs/16 §10 G-14~G-17 状态列；docs/GAP-REQ-002 G-14~G-17 + E-1/2/4/9/10/12/13 状态列。
- 待办移交：G-17 物理收敛挂 K-1/D-2 拍板（T-04 回填后）；E-8 纵深防护评估待需求方；backup.bats 在役联调（真推送链）未跑（离线 DRY_RUN 口径）。
