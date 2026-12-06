# DevBox 维护指南（含 Tailscale 密钥管理与取舍）

> 文档编号：GD-003 · 版本：v1.0 · 日期：2026-11-28 · 作者：zeek.zhao · 状态：已发布 · 维护章节：维护

## 1 范围

日常维护操作、凭证/密钥管理方案与取舍、故障排查入口。

## 2 Tailscale 密钥管理：建议与取舍（D29）

### 2.1 采用方案（本工程落地）

**reusable Auth Key 写在 values.yaml（不入库）+ 启动渲染 + state 命名卷持久化**。

| 层 | 物件 | 位置 | 保护 |
|---|---|---|---|
| 凭证 | Tailscale auth key（明文） | `config/values.yaml → devbox.tailscale.authKey` | gitignore；异地备份在私有 backup 仓 |
| 渲染产物 | `~/.config/devbox/tailscale-authkey`（0600） | 容器内，启动时生成 | 仅容器内可见 |
| 状态 | `tailscaled.state`（机器身份/节点密钥） | 命名卷 `devbox-tailscale` | 不入镜像；卷即持久 |

### 2.2 取舍说明

| 方案 | 优点 | 缺点 | 结论 |
|---|---|---|---|
| **Auth Key+values 渲染（采用）** | 单容器最简；轮换=改一行值并重启；无密钥丢失风险 | auth key 明文在 values.yaml（不入库，靠私有备份仓保护） | ✔ 推荐 |
| OAuth Client | 自动化批量发 key，适合多实例 | 单容器过重；secret 同样需加密，链路更长 | 多实例再评估 |
| 已登录 state 迁移 | 最接近"免登录"（含机器身份） | state 含节点私钥，泄漏影响面最大；换宿主/网卡漂移易失效 | ✘ 不采用 |
| 明文 key 环境变量（现状 TS_AUTHKEY） | 零改造 | 明文进 compose/日志风险 | 保留为兼容入口，非默认 |

### 2.3 轮换与吊销

1. Tailscale 管理台 revoke 旧 auth key（并按需移除旧设备）；
2. 生成新 key → 改 `config/values.yaml` 的 `devbox.tailscale.authKey`；
3. 重启容器（启动时自动渲染）；`docker volume rm devbox-tailscale` 可强制走首启链路（同时获得新机器身份）；
4. `develop/devbox/workbuddy/scripts/backup-values.sh` 推回备份仓。

## 3 日常维护

| 事项 | 命令/位置 |
|---|---|
| 服务健康 | `docker logs devbox`（entrypoint 六步日志）＋六端口 LISTEN（22/3000/3081/3430/8080/9090） |
| 鉴权网关 | auth-gate cookie secret 持久于 `/var/lib/devbox/cookie-secret`（重建后登录态保留需挂载或接受重新登录） |
| DSH 登录链接 | `docker exec devbox cat /run/devbox/dsh/url.txt` |
| 插件版本匹配 | `/usr/local/share/devbox/tools/build/plugin-version-match.sh` |
| 备份 | `data/`（bind）+ `docker volume`（tailscale state）＋ `config/values.yaml`（私有 backup 仓 `devbox-workbuddy/`） |

## 4 故障排查入口

- Web 路由/反代问题 → `config/caddy/Caddyfile`（D15/D16/D17/D18 fence 同源化注释）
- DSH/Magpie 启动 → `entrypoint.sh` start_dsh/start_magpie（D12 时序、D26 web-profile 播种）
- 构建失败 → `docs/issues/`（R1~R18 排障记录索引）＋ CI 日志
- 插件不加载 → dsh-web.log（profile bundles/依赖校验，TD-006/TD-007 结论）

## 5 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-11-28 | 首版发布（M12，含 D29 密钥方案） |


## 插件兼容口径（v11 C7/U2，如实标注）

`plugin-version-match.sh` 对**未声明 peerDeps 兼容范围**的插件走 `fallback-minor`（取最新 + 假定兼容）——这是「未被证明兼容」的乐观策略，不是兼容性背书。风险与对策：

- **关键插件**（核心工作流依赖）应在 `config/dsh/plugin-sources.yaml` / `config/magpie/plugin-sources.yaml` 写显式 `range` 约束（如 `^2.1.0`），匹配器优先尊重显式范围；
- 更新后如果插件行为异常，先回退 plugin-sources.yaml 到已知良好版本并重建镜像（运行期升级不持久，见 upgrade.sh 口径）；
- 面板单插件更新失败时按 troubleshooting.md《面板更新插件》四步归因，不要笼统重试。

## github: 源插件运行期边界（v12-2，如实标注）

`github:` 依赖在**构建期**由生成器固化为「`GH_PROXY_PREFIX`（可空）+ `https://codeload.github.com/<repo>/tar.gz/<ref>`」tarball spec 写进插件清单。该形态对运行期意味着：

- **运行期不可原地改源**：清单 spec 是构建期固化产物，运行期没有"重新解析 github: 并应用新前缀"的路径；
- GitHub 直连不可达且未配置 `GH_PROXY_PREFIX` 构建时，此类插件**在构建期就被跳过**（生成器告警，单点失败不拖垮整批）；已固化进清单的插件，运行期 GitHub 不通时面板点更新会失败——**需配置 `GH_PROXY_PREFIX` 重建镜像**，不是"点一下就成"；
- 生效环境的边界状态见 SERVICES.md「依赖源策略」段的自动标注（GH 直连不通 + 无前缀 + 清单含 github tarball spec 时输出提示）。

