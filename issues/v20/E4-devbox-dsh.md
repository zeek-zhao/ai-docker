# E4 devbox-dsh + 全栈

| 条目 | 内容 |
|---|---|
| 状态 | in_progress（D1/D2/D3 代码完成；D1 tools 镜像 CI 已验证（Chrome/烘焙/冒烟/边界五探针全绿）；D2 待 CI 全链验证中；D4/D5/D6 待做） |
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
| 2026-12-11 22:05 | D1/D3 收尾 + CI 修复链（558016b→96c8985 六提交）：D1 tools 层（Dockerfile.tools Chromium+playwright-core 烘焙+构建期冒烟；layers.yaml chain [tools,dsh]）CI 首验五探针全绿；D3 配置面（values gateway.{url,usage_key} → detect-env 渲染 MAGPIE_GW_URL/MAGPIE_GW_USAGE_KEY → compose devbox env 透传；MAGPIE_IMAGE 兼容模式保留）；CI 修复：①workflow 步内 \${{ }} 表达式致三链 startup failure → 改 shell 级 GITHUB_REF 判断（5f04ec2）；②build.sh all 分支误写 tools 致谱系校验缺 dsh state（96c8985）；③Dockerfile.tools 补 ARG SSH_REF 声明（引擎 from_arg 契约=FROM 前 ARG 显式声明） | tools 镜像已推送（tools-e93397b94bea）；dsh 全链 CI 复跑中 |
