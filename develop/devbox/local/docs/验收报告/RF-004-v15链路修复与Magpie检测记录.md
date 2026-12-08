# RF-004 · v15 链路修复与 Magpie Agent 检测记录（T1–T4）

> 编号：RF-004 · 版本：v1.0 · 日期：2026-12-08 · 维护人：zeek.zhao
> 依据：用户验收反馈（端口统一 8000 / 全站 https / Magpie 须检测到 DSH 等 Agent / 源策略国内优先 / magpie stable 通道）
> 分支：refactor/ts-magpie-arch · 提交 a39d256（T1+T2 代码）+ CI 回写 0ca0491（locks）
> 结论：T1/T3 全部达成并实测通过；T2 链路修复完成，Magpie 检测 Agent 的最终一步（上游供应商 key）按用户指示暂缓；T4 浏览器验收通过（见 §4）。

## 1. 变更清单

| 项 | 变更 | 验收 |
|---|---|---|
| T1.1 端口统一 | Caddyfile 站点 `:{$WEB_PORT:8000}`；compose devbox-ts 发布 `${WEB_PORT:-8000}`；全仓 `${WEB_PORT:-8080}`→8000；SSH 2222 保留 | LAN/TS IPv4/FQDN 三链路 `/login` 全 200 @ :8000 |
| T1.2 LAN IP | detect_lan_ip：LAN_IP env 优先 → `ip route get 1.1.1.1` src → 全局 addr 排除 lo/100.64-127/172.16-31；docker 段禁止入链接 | 卡 1 = https://10.22.67.213:8000 |
| T1.3 全站 https | 三卡链接全部 `https://…:8000`；Caddyfile magpie 上游 `header_up Host {host}` + Origin/Referer https | 首页 href 全 https；同页无混协议 |
| T1.4 源策略 | 08-source-policy.sh 国内代理优先（mirror→official→mirror-fallback），生效源日志 | 启动日志输出源策略 v15 行 |
| T1.5 magpie stable | mirror-sync 解析 releases/latest tag → ghcr 无该 tag 回落镜像最高 semver tag → crane digest；推 `<ver>-<date>` + `stable`（弃 latest）；build-magpie continue-on-error | CI 产出 0.1.5906-20261207-1441，lock 回写（0ca0491） |
| T2 Magpie 检测 Agent | 根因：网关「0 个模型 · 尚无 Agent 经由此路由」——magpie 无上游供应商 → DSH 经网关无成功调用 → agents-state.agents 恒空。修复：入口脚本 MAGPIE_PROVIDERS 种子（幂等 provider add）+ compose 透传 + .env.example 说明 | 链路已通；Agent 出现条件=添加供应商 key 后 DSH 经网关完成首次调用 |
| T3 可靠性 | devbox depends_on magpie service_healthy；SERVICES.md 探针 DSH/Magpie 均 UP | 容器三服务 healthy |
| 附带修复 | 80-services.sh 调 gen-homepage 时 env 剥离致 LAN_IP 丢失；镜像内旧 gen-homepage 副本遮蔽只读挂载（改挂 /usr/local/share/devbox/tools/runtime/ 首选路径）；10-base.sh sed `\$WEB_PORT` 展开 `\8000` 触发 Invalid back reference（`[$]` 字面匹配修复） | 容器启动一次通过，healthy |

## 2. Magpie Agent 检测机制（排查结论，供后续维护）

- magpie 的「使用/Agents」页数据源 = 服务端 agents-state.json 的 `agents` 数组；客户端能力目录 `clients` 含 118 项（含 `dsh`）。
- Agent 只有在**经网关成功完成调用**后才会出现在列表（网关横幅「尚无 Agent 经由此路由」即此判据）；失败的调用不登记。
- 网关无上游供应商时 `/v1/models` 为空，任何调用都无法成功 → 列表恒空。
- 官方远程接入路径 `magpie agent config dsh --gateway <url> --key-env <NAME>` 要求 magpie 先有模型，否则拒绝生成配置。
- 遗留动作（用户侧）：在 Magpie 设置→供应商添加智谱 GLM key（或 .env 设 `MAGPIE_PROVIDERS=zhipu=sk-xxx` 后重建 magpie 容器），DSH 经网关发起一次对话即可在「使用」页看到 DSH。

## 3. 部署态（实测 2026-12-08 00:30）

- 三容器 healthy：devbox / devbox-magpie（stable 0.1.5907，digest 锁定 21aef965） / devbox-ts。
- 首页 services.yaml：三卡链接全部 `https://<LAN|TS-IPv4|FQDN>:8000/...`，DSH/Magpie 凭据动态注入。
- Caddy :8000 TLS 自签；/magpie/ 无 k 门禁 302 → ?k= 兑换 200；/dsh/?token= 流 200。

## 4. 浏览器验收（agent-browser 0.45.0，Chromium）

| # | 用例 | 结果 |
|---|---|---|
| B1 | https://10.22.67.213:8000/login 登录 → 首页 | ✅ 三卡渲染，href 全 https://…:8000 |
| B2 | /term/ | ✅ ttyd 终端页 |
| B3 | /file-share/ 与 /sys-share/ | ✅ 各自登录页（会话门禁正常） |
| B4 | FQDN 链路 /dsh/?token=… → 网关登录 → DSH | ✅ 落地 /dsh/（截图 v15-dsh.png） |
| B5 | FQDN /magpie/?k=… | ✅ 200 免密进入面板（截图 v15-magpie.png） |
| B6 | 网关页横幅 | ✅ 「0 个模型 · 尚无 Agent 经由此路由」（符合 §2 机制，key 待用户添加） |

## 5. 待办与风险

| 项 | 状态 | 说明 |
|---|---|---|
| 上游供应商 key | ⏳ 用户侧 | 无 key 期间 Magpie「使用」页不显示 Agent（机制见 §2，非缺陷） |
| mirror-lock stable 字段 | ✅ 下一轮 CI 回写 | a39d256 已推，push 触发会以 stable 通道重写 locks |
| 合并 local | ⏳ 待用户确认 | 未经明确指令不合并 |
