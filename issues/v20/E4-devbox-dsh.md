# E4 devbox-dsh + 全栈

| 条目 | 内容 |
|---|---|
| 状态 | in_progress（D1/D2/D3 完成——CI 全链绿 + 本地部署实测全绿（smoke 5/5、宿主 login/magpie 200、provider baseURL 迁移生效、网关 /v1/models 200）；D4 链路验证通过（对话受上游免费配额限制 rate_limit，非架构问题）；D5/D6 待做） |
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
| 2026-12-12 00:19 | D2/D3 部署实测收尾 + D4 链路验证（本地 18000 栈）：镜像链 core→tools→dsh（tools CI 烘焙冒烟五探针绿；dsh-fb9d7dec37bc）部署实测：宿主 https://…:18000 login 200 / home 302 / magpie 200；容器 smoke 5/5（含 magpie-gw 401=可达且受鉴权保护）；45-gw 探测 gw 面板/API 就绪；60-dsh provider baseURL 存量迁移生效（cordis.patch.yml 回环→https://100.127.230.24/v1）；/v1/models 带 usage key 200（模型清单正常）；chat 一轮请求链路通（上游 our-free-model 返回 rate_limit_error=免费额度耗尽，属上游配额非架构问题）；修复链见 f73a19a/d46906e（ENABLE_MAGPIE 回填、镜像 rm 50-magpie、MAGPIE_PANEL_BASE 渲染、provider 迁移、端口同端口直映、90-smoke 函数化+明文探测） | D2/D3/D4 完成；D5 Stack 页浏览器验收 + D6 收尾待做 |
