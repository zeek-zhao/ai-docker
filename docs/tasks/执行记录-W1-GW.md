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
