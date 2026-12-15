# 04 · mcp-gw 变更记录（回溯）
> v23 整理注记（2026-12-15）：本件自顶层 docs/ 迁入 docs/方案/（原名保留，git mv 保历史）。

> **v22 上收注记（2026-12-15）**：本文件自 solutions/mcp-gw/docs/04-变更记录.md 整体上收。内容未改写。

> 本文件为方案变更总账（T-19/G-18 建立，2026-12-15）。回溯自仓库提交史与
> docs/方案/mcp-gw-03-验证记录.md；细粒度验证依据见 docs/方案/mcp-gw-03-验证记录.md。

## 1 里程碑回溯

| 时点 | 变更 | 依据/批次 |
|---|---|---|
| 2026-12-13 | v1.0 首版：v3 配置契约（meta.schema_version 3.0）、完全构建镜像、四阶段部署外壳、11 用例治理测试 | docs/方案/mcp-gw-01-方案.md §6 修订历史 |
| 2026-12-14 | restore.sh 统一还原入口落地（L1~L4、--dry-run/--json/--yes、退出码 0/1/2/3/4/5/6/64/130、flock 锁、pre-restore 备份、verify 未过回滚） | 24a0088（T-16 契约，docs/规范/15 §4.9） |
| 2026-12-14 拍板 | B-2 分层构建引擎双接入（mcp-gw 与 magpie-gw 均入 common/layered-image-build 清单，推翻「mcp-gw 暂缓」推荐） | docs/tasks/待确认清单-20261214 |
| 2026-12-15 | TS-03：勘查确认 mcp-gw 内无 Tailscale 调用点（设备 API 指纹全域零命中），ts-thinshell.bats 断言登记 | 本链 commit |
| 2026-12-15 | IMG-02：`layered/`（layers.yaml+build.sh 薄壳）接入 common/layered-image-build 引擎，chain=plugins→final，上游摘要钉定；layered-schema.bats 7 例绿 | 8b73173 |
| 2026-12-15 | T-19 域 C（G-19 tools 三分区 runtime/ops/build+全引用同步；G-18 本文件建立；BK-01 mcp-gw 侧：分叉 backup-lib.sh 删除、三备份脚本接 common 探测链、restore.sh pre-restore 钩子位接 bk_pre_restore_hook、backup-chain.bats 4 例离线验收；GAP-11 C-701~C-705 引用补挂；GAP-14 表列刷新） | 本链 commit |

## 2 拍板与外部依赖登记

| 项 | 状态 |
|---|---|
| B-2（分层引擎双接入） | 已拍板 2026-12-14；已执行（IMG-02，8b73173） |
| B-1（GAP-10 部署台账：生产配置元信息入部署台账，registry 只管镜像） | 已拍板 2026-12-14；实施待登记方式落地，归新登记 |
| B-3（GAP-22 快照保留 5 份+weekly patrol 定时） | 已拍板 2026-12-14；实施归 Wave-BK BK-03，本链未动 |
| GAP-07（CI 触发白名单 C-701） | 归 T-07 Batch1（CI 批），引用已挂 docs/方案/mcp-gw-01-方案.md、mcp-gw-03-验证记录.md |
| GAP-12（密钥拦截出处勘误） | 归 T-20 Batch1 |
| GAP-13（AGENTS 名册随 T-02 退役同步） | 归 T-02 联动 |
| GAP-15（verify 探针协议版本可配置化） | 备忘级，非阻塞 |
| GAP-16（公网化前置条件边界备案） | 已备案于 GAP-REQ-001，不改实现 |
| GAP-18/GAP-19（mcp-hub/DSH 消费配置面勘查） | 待勘查（新登记） |

## 3 修订历史

| 版本 | 日期 | 作者 | 说明 |
|---|---|---|---|
| v1.0 | 2026-12-15 | zeek.zhao | 首版：回溯 v1.0 首版至 T-19 域 C 里程碑；登记拍板与外部依赖 |
| — | 2026-12-15 | zeek.zhao | v23 整理：自顶层 docs/ 迁入 docs/方案/（原名保留），文首加迁移注记 |
| — | 2026-12-15 | zeek.zhao | v23 引用面收尾：正文简写路径按四件套语境修正（裸 docs/01/03/04 改 docs/方案/mcp-gw-01/03/04 全名） |
