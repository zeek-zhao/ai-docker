# 04 · magpie-gw 变更记录（回溯）
> v23 整理注记（2026-12-15）：本件自顶层 docs/ 迁入 docs/方案/（原名保留，git mv 保历史）。

> **v22 上收注记（2026-12-15）**：本文件自 solutions/magpie-gw/docs/04-变更记录.md 整体上收至顶层 docs/。内容未改写。

> 本文件为方案变更总账（T-19/G-16 建立，2026-12-15）。回溯自仓库提交史与
> v20 系列里程碑；细粒度排障见 `过程记录.md`（历史口径）。

## 1 里程碑回溯

| 时点 | 变更 | 依据/批次 |
|---|---|---|
| 2026-12（v20-P2/P3） | 配置一份化：STATE(gw-state.yaml) 退役 → `deploy/config.yaml` 软链入口；install v6 双源菜单；gen-help 解耦备份下载；verify/redeploy 对齐；:80 提示页下线（复查⑦）；:443 归 tailscale serve（P4.2m/o）；/help 密码门方案二（账号进唯一源） | 2af9b43、9e3cd4c、189fa48 等 |
| 2026-12（v20-P4） | yaml-only token 源（backup-lib deploy.gh_token，批示②）；gen-help GEN_DIR 化；quality-check 逐服务质检器；kit 部署链九项修复与裸跑自适配（P4.2 系列）；TS 固定名守卫（P4.4）；插件烘焙（P4.3/P4.6）；root 卷属主自修+gosu 降权（P4.5）；DNS netns 直连公共 DNS（P4.5） | 3290dc5、cfad676、5a9b6f5、446d929、c59da02、cf02b54、435f9e7 等 |
| 2026-12-12 | verify-gw.sh v1.0（独立验证脚本，PASS=18 判据）；fetch-config v2（单文件直落） | 8b73173 前 |
| 2026-12-14 | 独立方案定版 REQ-002（形态 A：独立方案+附加组件编排+渲染归属归位）；restore.sh 落地（T-16 统一契约 L1-L4） | 24a0088、7f69818 |
| 2026-12-14 | W0-TS：六件迁 `common/ts` 薄壳转发（tools/tailscale/ 包自包含 scripts/tests） | 26b4ecd |
| 2026-12-14 拍板 | B-2 分层构建引擎双接入（mcp-gw 与 magpie-gw 均入 common/layered-image-build 清单） | docs/tasks/待确认清单-20261214 |
| 2026-12-15 | IMG-02：`layered/`（layers.yaml+build.sh 薄壳）接入引擎，chain=plugins→final，上游摘要钉定 0.1.5951；layered-schema.bats 7 例绿 | 8b73173 |
| 2026-12-15 | T-19 域 C（G-14 bats 红线改造 ROOT 注入；G-15 tools 三分区+verify-gw.sh→runtime/verify.sh 更名；G-16 编号化建 01/04；E-1 模板对齐 cfg_resolve 新 schema；E-2/E-4/E-9/E-10/E-12 文案口径修正；E-13 在役核对闭合；G-17 登记挂拍板） | 本链 commit |

## 2 拍板与外部依赖登记

| 项 | 状态 |
|---|---|
| K-1/D-2（deploy/ 与 deploy-kit/ 双口径收敛，G-17） | 挂拍板；已登记（docs/方案/magpie-gw-01-方案.md §7），拍板前不动手 |
| E-8（备份快照纵深防护评估） | 需求方/运维，未启动 |
| E-11（redeploy 旧态输入残留收口） | T-16 在途 |
| E-14/E-15（kit 包名/CI GC 与 buildx cache） | T-07/T-08 CI 域批次 |

## 3 修订历史

| 版本 | 日期 | 作者 | 说明 |
|---|---|---|---|
| v1.0 | 2026-12-15 | zeek.zhao | 首版：v20-P2 起里程碑回溯 + 拍板与外部依赖登记（T-19/G-16） |
| — | 2026-12-15 | zeek.zhao | v23 整理：自顶层 docs/ 迁入 docs/方案/（原名保留），文首加迁移注记 |
| — | 2026-12-15 | zeek.zhao | v23 引用面收尾：§2 拍板登记行 K-1/D-2 挂账位置改 docs/方案/magpie-gw-01-方案.md §7（原简写 docs/01 按方案内时代语义映射） |
