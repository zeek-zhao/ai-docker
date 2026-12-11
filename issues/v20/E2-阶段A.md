# E2 阶段A：magpie-gw + magpie-ts + devbox-stack 首秀

| 条目 | 内容 |
|---|---|
| 状态 | pending（E1 合入后并发开工，分支 feat/v20-phase-a） |
| 手册步骤 | E2（docs/v20-执行验收手册.md §3） |
| 并发说明 | 与 E3 并发：独立分支、独立目录（solutions/magpie-gw、devbox-ts、新建 devbox-stack），互改文件清单：仅 workflows 各自文件 + docs |
| 验收标准 | ① magpie-gw-build / devbox-ts-build / devbox-stack-ci 全绿（含 e2e）；② ghcr 出现 magpie-gw（三件套+版本 tag）与 devbox-stack:kit/kit-时间；③ Stack 页 e2e 断言列出 magpie-gw 服务；④ 213 实栈抽查登录+聊天；⑤ 时间 tag 保留 3 个 |

## 任务拆解

| # | 任务 | 依据 |
|---|---|---|
| A1 | magpie-gw 产出命名迁移：workflow 构建推送唯一镜像 `magpie-gw`（gw-* 三件套 + 版本 tag，对齐三件套规范） | 01 §4.4/§5.2、Q2 |
| A2 | devbox-ts CI：ts 层构建 + 节点 magpie-ts + 443 聚合探针 | 01 §4.2、02 §7.2 |
| A3 | devbox-stack 镜像首建（tag kit/kit-时间）：compose 渲染模板 + config/deploy 入口 + manifest + Stack 页资源 | 01 §6 |
| A4 | magpie-gw bats + e2e（浏览器 MCP：登录/Providers/聊天） | 01 §7.2 |
| A5 | devbox-stack-ci 工作流（渲染校验 + kit 干跑 + e2e：config→deploy 临时栈→Stack 页断言） | 01 §7.2 |
| A6 | 213 只读抽查实栈 + 记录 | 手册 E2 |

## 执行记录

| 时间 | 内容 | 结果 |
|---|---|---|
