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
