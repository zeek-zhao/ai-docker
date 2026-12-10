# 方案:magpie-gw 独立网关部署(分支 feat/magpie-gw · orphan 空分支)

- 日期:2026-12-10 · 维护:zeek.zhao · 状态:已确认(用户 2026-12-10 批示)
- 关联:main 分支 solutions/devbox(v6.5,SHA 70d6c60)——docker 相关配置复用/迁移共用

## 1. 目标
在一台服务器上以最小形态部署「Tailscale + Magpie 纯网关」,对外提供模型(/v1)与 MCP 服务器;其他服务器仅运行 DSH 及相关服务,自行配置指向网关。测试覆盖模型、MCP、插件与脱敏,支持自动+手动两种执行方式。

## 2. 决策记录(用户批示)
| 项 | 决策 |
|---|---|
| 仓库结构 | 沿用当前仓库结构;主分支 docker 配置迁移复用 |
| TS 节点名 | 固定 `magpie-ts` |
| 分支 | orphan 空分支 feat/magpie-gw |
| 脱敏 | magpie 内置默认规则,默认启用,不改规则集 |
| 插件 | magpie 面板/CLI 可安装,经 gateway-key 授权对外供给 |
| 测试 | 模拟真实人工场景:浏览器 MCP + shell 交互 |
| 备份 | TS/网关接入/服务器地址与密钥更新到既有私有备份仓 |

## 3. 形态
- 网关服务器:仅 2 容器 `devbox-ts`(TS 节点 magpie-ts)+ `magpie`(gateway 模式),共享 netns;对外 `TS_IP:3425`(tailnet WireGuard 加密,不再套 https 反代)。
- 其他服务器:DSH provider/MCP 指向 `http://<TS_IP>:3425/v1`,密钥经 env 注入;轮换 = 改 env + 重启,settings.yaml 不动。

## 4. 里程碑
- M0 本文档 + 分支骨架(本 commit)
- M1 solutions/magpie-gw/(docker-compose/deploy-up/deploy-state.example,TS_NODE_NAME=magpie-ts 校验)
- M1.5 本机部署实测
- M2 测试用例 tests/magpie-gw/(模型/MCP/插件/脱敏;run.sh 自动 + --manual 手动)+ CI job
- M2.5 备份仓更新 + 恢复演练
- M3 浏览器真实场景验收 + README(接入指引)+ 清理

## 5. 风险
- TS 节点名冲突:deploy-up 启动校验 tailscale status 实测比对,不符拒绝启动。
- 3425 明文 http:仅限 tailnet 内;如需公网暴露必须再评估 mtls/https(magpie 原生支持,本期不做)。
