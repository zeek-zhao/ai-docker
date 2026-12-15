# magpie-gw · 现实差异

| 项目 | 内容 |
|---|---|
| 版本 | v0.2 |
| 状态 | 骨架已建，内容随实施验收滚动补齐 |
| 修订 | v23（2026-12-15）按 docs/规范/23-方案文档管理规范 §5.2 补建 |

| # | 事项 | 方案口径（目标态） | 现实（现役栈） | 处置 | 切换状态 |
|---|---|---|---|---|---|
| 1 | 栈形态 | 两容器（网关容器复用 devbox-gw 镜像 + magpie 应用） | 三容器（devbox-gw/sidecar 旧形态 + magpie-gw + caddy 独立挂载） | 栈切换列入阶段三实施清单 | 本轮代码已切换（分支 feat/v23-magpie-stack），待 GW-6 真机验收收敛 |
| 2 | 问卷规模 | 10 问（含网关联动 ENABLE_TAILSCALE/TS_AUTHKEY/GW_IMAGE） | 现役部署未走 installer，手工 env | installer 实装后切换 | 本轮代码已切换（分支 feat/v23-magpie-stack），待 GW-6 真机验收收敛 |
| 3 | gateway key 命名 | GATEWAY_KEY | 历史值 MAGPIE_GW_USAGE_KEY | 手册 v2.1 已改名，切换时 env 同步 | 不变 |

## 修订历史

| 版本 | 日期 | 修订人 | 修订说明 |
|---|---|---|---|
| v0.2 | 2026-12-15 | zeek.zhao | 差异表增「切换状态」列：差异 1/2 标本轮代码已切换（GW-3，分支 feat/v23-magpie-stack：compose 两容器模板 + 问卷/env 契约对齐），待 GW-6 真机验收收敛；差异 3 不变 |
| v0.1 | 2026-12-15 | zeek.zhao | 骨架补建（差异 1~3） |
