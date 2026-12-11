# E4 devbox-dsh + 全栈

| 条目 | 内容 |
|---|---|
| 状态 | pending（依赖 E2+E3 合入） |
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
