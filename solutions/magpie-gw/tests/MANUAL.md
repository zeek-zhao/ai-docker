# magpie-gw 手动验收用例（浏览器真实场景 · M3）

> 前置：`./deploy-up.sh up -d` 且 `tests/gateway.sh` 全绿。面板地址：`http://<TS_IP>:3430/?k=<WEB_KEY>`（deploy-state.yaml 取值）。

| # | 场景 | 步骤 | 通过标准 |
|---|------|------|----------|
| M1 | 面板登录 | TS 网内浏览器打开面板 URL | 进入仪表盘，无 401 |
| M2 | 插件面板安装 | Settings→Plugins 搜索任一插件并安装 | 安装成功且 `docker exec magpie-gw magpie plugin list` 出现该插件 |
| M3 | 上游账号接入 | Settings→Providers/Add account 完成 OAuth（面板内操作） | 账号列表出现且状态正常 |
| M4 | 真实模型调用 | 完成后：`curl -s http://<TS_IP>:3425/v1/chat/completions -H "Authorization: Bearer <GW_KEY>" -d '{"model":"<可用模型>","messages":[{"role":"user","content":"ping"}]}'` | 返回正常 completion，非 401/503 |
| M5 | MCP 调用 | 面板接入任一 MCP server 后按其工具发起调用 | 工具返回结果 |
| M6 | 脱敏抽查 | 经网关发一次含手机号/邮箱的对话，检查面板请求日志 | 日志中敏感串被遮蔽（内置默认规则） |
| M7 | 远端 DSH 接入 | 在另一台服务器 DSH 配 `baseURL: http://<TS_IP>:3425/v1` + gateway key，发一次对话 | DSH 会话正常出模型回复 |

结论记录：完成一项在下行追加 `M<n> PASS <日期> <证据摘要>`。

- M1 PASS 2026-12-10 Windows 浏览器（tailnet 外设备）经 http://100.91.201.123:3430/?k= 登录成功，进入供应商/插件/脱敏各页。
- M2 PASS 2026-12-10 面板「发现」页安装 opencode-gitlab-auth（约 2 分钟），CLI `magpie plugin list` 出现 `opencode-gitlab-auth@latest`。
- M6 部分 PASS 2026-12-10 脱敏页显示「关闭脱敏」（= 开启态），`magpie settings get redact`=on；端到端脱敏抽查依赖 M4 流量后补。
