# E4 devbox-dsh + 全栈

| 条目 | 内容 |
|---|---|
| 状态 | **done**（D1–D6 全部完成；CI 四工作流 ba10cea 全绿；PR #70 已合并 main @9567dee） |
| 手册步骤 | E4（docs/v20-执行验收手册.md §3） |
| 验收标准 | ① devbox-dsh-build 全绿（含 e2e）；② 端到端对话一轮成功（magpie 网关供给）；③ Stack 页全栈服务健康；④ devbox-ts 伴随开关生效；⑤ 时间 tag 保留策略生效 |

## 任务拆解

| # | 任务 | 说明 |
|---|---|---|
| D1 | tools 层重建（playwright/chromium + 浏览器 MCP 烘焙，冒烟 about:blank） | E1 已拆骨架，此处实装+构建 |
| D2 | dsh 层重建（摘除全部 Magpie 部署面） | 面板/服务/link 全部改走 magpie-gw |
| D3 | devbox-dsh 使用 devbox-ts 伴随链路验证 | manifest 开关 → 本机 TS 接入（02 §7.3） |
| D4 | magpie 地址下发端到端 | kit values 配 TS IPv4 → provider 注册 → 网关对话一轮 |
| D5 | devbox-stack 全栈部署 + Stack 页全量展示 | magpie-gw + devbox-dsh |
| D6 | devbox-dsh e2e（临时栈：登录/DSH 面板/对话冒烟） | 01 §7.2 |

## 执行记录

| 时间 | 内容 | 结果 |
|---|---|---|
| 2026-12-11 21:30 | D2 dsh 层摘除 Magpie 部署面（feat/v20-dsh-fullstack）：compose 删 magpie 服务与卷（三容器→两容器）；50-magpie.sh→45-gw.sh（网关模式探测 MAGPIE_PANEL_BASE/magpie/ 置 enabled 标记，函数名兼容基线调用点，兼容模式保留内嵌路径）；Caddyfile 全部 magpie 上游改 {$MAGPIE_PANEL_BASE}/{$MAGPIE_API_BASE} 占位注入（缺省回环不破坏存量）；settings.yaml baseURL→{{MAGPIE_GW_URL}}/v1 + 60-dsh 渲染与存量迁移；删 magpie-backup/restore 工具与 MG 面板升级用例；magpie.bats→gw.bats（GW1-5）；90-smoke/smoke/entry-matrix 用例 gw 模式感知（不可达显式 SKIP）；D5 自描述同步（README/AGENTS 三容器→两容器） | 代码完成；compose config VALID；CI 验证待跑 |
| 2026-12-12 01:28 | D5 浏览器验收完成 + 三个 gw 代理缺陷修复（镜像 dsh-ab3a126a1ad5→136f0473a1a0 两轮收编）：①detect-env 渲染 DEV_PASSWORD/MAGPIE_WEB_KEY（values 固定密码，10-base 随机生成作废）；②Caddyfile gw 上游 5 处 transport http{tls_insecure_skip_verify} 补齐（/v1 上游原裸 upstream 无 transport → 自签证书握手 502）；③**header_up Host {host}→{upstream_hostport}**（gw 站点按 Host 匹配，透传 devbox 域名落空响应 200 空 body——v15 本地 magpie 语义在 gw 模式失效）；④gw Caddyfile（solutions/magpie-gw/caddy/Caddyfile，bind mount 直生效）两站点补 handle_path /magpie/* + /magpie 重定向（gw 原无 /magpie 前缀路由，透传 404 page not found）；⑤Caddyfile 部署源随 dsh 层 COPY（layers.yaml copy_entries + Dockerfile.dsh COPY config/vpn/Caddyfile，基层未滚动也能部署 gw 版）；⑥dev Password 值格式教训：sed "…\\&…" 双引号里反斜杠保留传 sed 成字面 &（10-base 用 &）；busybox 与 GNU sed 对 a\ 多行行为差异注意。浏览器终验：login→首页卡片（Magpie key 渲染）→/magpie/?k=→SPA 全侧边栏（供应商 Our Free Model 23 模型已登录、网关页「运行中·22 模型·五种 API 一个地址」） | D5 完成；D6 收尾/PR 待做  | D5 完成 |
| 2026-12-12 08:50 | D6 收口：CI ba10cea 四工作流全绿（devbox-ssh/ts/dsh/magpie-gw build success）；PR #70（E4 全栈 GW 接入）以 merge 方式合入 main @9567dee；E4 关闭。遗留跟踪：镜像分层滚动（基层含新 Caddyfile 后 dsh COPY 可评估移除）；271 行 README 部署小节待随 E5 kit 化更新 | E4 done | 渲染 DEV_PASSWORD/MAGPIE_WEB_KEY（values 固定密码，10-base 随机生成作废）；②Caddyfile gw 上游 5 处 transport http{tls_insecure_skip_verify} 补齐（/v1 上游原裸 upstream 无 transport → 自签证书握手 502）；③**header_up Host {host}→{upstream_hostport}**（gw 站点按 Host 匹配，透传 devbox 域名落空响应 200 空 body——v15 本地 magpie 语义在 gw 模式失效）；④gw Caddyfile（solutions/magpie-gw/caddy/Caddyfile，bind mount 直生效）两站点补 handle_path /magpie/* + /magpie 重定向（gw 原无 /magpie 前缀路由，透传 404 page not found）；⑤Caddyfile 部署源随 dsh 层 COPY（layers.yaml copy_entries + Dockerfile.dsh COPY config/vpn/Caddyfile，基层未滚动也能部署 gw 版）；⑥dev Password 值格式教训：sed "…\\&…" 双引号里反斜杠保留传 sed 成字面 &（10-base 用 &）；busybox 与 GNU sed 对 a\ 多行行为差异注意。浏览器终验：login→首页卡片（Magpie key 渲染）→/magpie/?k=→SPA 全侧边栏（供应商 Our Free Model 23 模型已登录、网关页「运行中·22 模型·五种 API 一个地址」） | D5 完成；D6 收尾/PR 待做 |
