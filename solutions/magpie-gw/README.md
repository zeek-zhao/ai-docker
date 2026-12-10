# magpie-gw —— Magpie 独立纯网关方案（solutions/magpie-gw）

> 一台服务器只跑 Tailscale + Magpie 双容器，tailnet 内任何机器的 DSH 经 `http://<TS_IP>:3425/v1` 直连网关。
> 方案文档：`issues/20261210-magpie-gw独立网关-phase1方案.md`（方案对比与决策记录）。

## 1. 部署（本机）

```bash
cd solutions/magpie-gw
cp deploy-state.yaml.example deploy-state.yaml   # 填 authkey/网关 key/面板 key
./deploy-up.sh up -d                              # 硬校验节点名=magpie-ts、密钥非空
./tests/gateway.sh                                # T1-T10 自动自检
```

- TS 节点名固定 `magpie-ts`（独立身份卷 `magpie-gw_magpie-gw-ts-state`，可与本机其他 TS 容器共存）。
- 首启后回填 `deploy-state.yaml` 的 `tailscale.ts_ipv4`（`docker exec magpie-gw-ts tailscale ip -4`）。
- 密钥早于数据卷生成时 `deploy-up.sh` 会显式补种 `deploy-seed` key（M1.5 实测补种必要）。

## 2. 远端 DSH 接入（其他服务器）

在目标服务器 DSH 的 provider 配置（对应 profiles/*/cordis.patch.yml）：

```yaml
providers:
  magpie:
    displayName: Magpie 网关
    apiKeyEnv: MAGPIE_GATEWAY_KEY          # 值 = deploy-state.yaml magpie.gateway_key
    baseURL: http://<ts_ipv4>:3425/v1      # ts_ipv4 首启回填后下发
```

`MAGPIE_GATEWAY_KEY` 注入该服务器 DSH 进程环境即可，无需其他配置。

## 3. 面板

`http://<ts_ipv4>:3430/?k=<web_key>`（仅 tailnet 可达；面板可完成插件安装/上游账号 OAuth/脱敏管理）。
脱敏默认开启（glue 接线 `MAGPIE_REDACT=1 → magpie settings set redact on`，内置默认规则）。

## 4. 验收状态（2026-12-10）

- 自动：`tests/gateway.sh` T1–T10 全绿（本机实测）。
- 浏览器实测：M1 面板登录 PASS（跨设备经 TS 访问）；M2 面板插件安装 PASS（opencode-gitlab-auth）。
- 待用户操作：M3 上游账号 OAuth、M4 真实模型调用、M5 MCP 调用、M7 远端 DSH 接入（见 tests/MANUAL.md）。

## 5. 已知问题

- `develop/devbox/local/scripts/backup-deploy-values.sh` 首推必跳过（`git diff --quiet` 对全新未跟踪文件恒 true）；magpie-gw 备份暂以手工按同约定推送私有仓 `backup/magpie-gw/146-gw.yaml` + `index.yaml`（2026-12-10 已推送）。devbox 工具修复归 devbox 方案。
