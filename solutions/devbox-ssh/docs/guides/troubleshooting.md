# GD-005 异常处理手册（troubleshooting）

> 文档编号：GD-005 · 版本：v1.0 · 日期：2026-11-28 · 覆盖：M1-M13 已知故障模式（与 issues/README R1-R19 对应）

## 1. 容器启动类

### 1.1 容器反复退出 / Exit(1)
1. `docker logs devbox` 看 `[entrypoint]` 最后一行；
2. 已知模式：`set -euo pipefail` 对管道吞错敏感（R5/R19）——若卡在服务启动行，检查 `/tmp/dsh-web.log`、`/tmp/magpie-web.log`；
3. 密码未设时自动随机生成（TD-009/D30），日志出现「随机生成」属正常。

### 1.2 端口冲突
- 8080/2222 被占：compose 改 `WEB_PORT`/`SSH_PORT`；容器名冲突：`docker rm -f devbox`。

## 2. 网页服务类

### 2.1 登录后 401/403
- DSH 401：`DSH_PUBLIC_URL` 必须与浏览器实际入口一致（宿主端口/Tailscale IP 形态），`--trusted-host` 由 entrypoint 自动推导；
- Magpie 401「isn't signed in」：先访问 `/magpie/?k=<key>` 兑换，再开 `/magpie/`；
- 403「answers own page only」（写类 API）：确认镜像 ≥ D18（Origin/Referer 同源化已内建）。

### 2.2 503「未启用」
- `/dsh/` `/magpie/` 503：compose 缺 `ENABLE_DSH=1`/`ENABLE_MAGPIE=1`。

### 2.3 filebrowser 无法登录/看不到文件
- 密码与 dev 一致；scope=root`.`（相对），文件在 `/home/dev/data`；D18 前版本存在 scope 双重叠加 404（R13 已修）。

## 3. Tailscale 类

### 3.1 启动未自动登录
- 检查 `config/values.yaml` 的 `devbox.tailscale.authKey` 是否已填；容器内 `~/.config/devbox/tailscale-authkey` 应存在；日志应有「使用 auth key 登录」；
- state 卷存在但登录失效：`docker exec devbox tailscale logout` 后重启容器重走首启。

### 3.2 hostname 变成 devbox-1/-2
- tailnet 重名自动加后缀；管理台删旧设备后重启容器恢复 `devbox`（R19 修复后行为稳定）。

### 3.3 exit-node 不生效
- 需管理台 approve 本设备为 subnet/exit-node 路由（`--advertise-exit-node` 只广播）。

## 4. DSH/Magpie 插件类

### 4.1 插件面板为空/更新报错
- 确认镜像含 web-profile 播种（≥ M10/D26）；`docker exec devbox ls /home/dev/.dsh/profiles/web/node_modules`；
- 「声明了但没安装」：bundles 与 dependencies 不一致（R17，已由 jq 链同步剔除修复）。

### 4.2 pnpm「Switching to the store」
- 模板 `.npmrc` 已固定 store-dir（D27）；若仍出现，属 store 损坏，可 `rm -rf ~/.pnpm-store` 后重跑 pnpm install（全量重装，最后手段）。

### 4.3 插件版本匹配
- 容器内 `plugin-version-match.sh <插件名> --dsh <版本>`；批量升级走 `upgrade.sh`（通道 4）。

## 5. Magpie agent「不显示」专题（T13.9/D36 根因档案）

**现象**：Magpie 面板 Sessions/agent 列表长期为空，但 DSH 侧 LLM 供给正常。

**根因（M11 确诊）**：
1. 快照恢复的 cordis patch（llm-pi-ai）中 `maxTokensField` 字段值被快照脱敏替换成字面 `<REDACTED>`，不符合 schema 枚举（合法值仅 `max_completion_tokens`/`max_tokens`）→ patch 激活即 `ValidationError` → **面板注册层失败** → agent/provider 不显示；
2. **代理供给与面板注册是两条独立链路**：DSH 的模型请求直接指向 Magpie 网关 `http://127.0.0.1:3425/v1`（免网页认证，Caddy `/v1/*` 直通 + `MAGPIE_TRUST_PROXY=1`），不经过 patch 注册——这就是「agent 不显示却仍能代理」的原因；
3. M11 修正 `maxTokensField: "max_tokens"` 后 patch 激活；agent 记录的出现还需要**真实对话流量**（无会话=无记录，属正常）。

**自查顺序**：`docker logs devbox | grep -i validationerror` → 无报错即注册成功；`curl -s http://127.0.0.1:3425/v1/models` → 200 即供给链路正常；DSH 内发起一次对话后面板 Sessions 应出现记录。

## 6. 密码与凭证

- 忘记随机密码：`docker exec devbox cat /run/devbox/SERVICES.md`（生成时已写入）；
- 弱密码警告：日志「弱密码…放行」属 D30 设计（联调便利），公网部署请传 `-e DEV_PASSWORD=<强密码>`。

## 7. 升级失败

- `upgrade.sh` 某通道失败不影响其余通道（逐步 `|| warn`）；dsh/magpie 升级失败保留旧版本；
- 镜像级回滚：`docker run` 指定旧 tag（GHCR 保留全部 `YYYYMMDD-HHmm`）。

## 8. 修订历史

| 版本 | 日期 | 说明 |
|------|------|------|
| v1.0 | 2026-11-28 | 首版（含 Magpie agent 根因档案） |
| v1.1 | 2026-12-06 | v11 C6：新增《面板更新插件》四步分层排查（registry/lock 源/代理/错误路径，配 dsh-plugin-doctor.sh） |

## R28-R31（M26 交互配置期登记）

- **R28 compose interpolation shell 覆盖**：调用方 shell 环境变量优先于 .env，同名问名切换后容器仍旧名 Conflict。安装器已 `unset DEVBOX_NAME DEVBOX_DIR` + `--env-file` 显式指定。
- **R29 --enable-key 误重启**：NAME 缺省回落 devbox 会重启主实例；已改为从 `$DIR/.env` 读 DEVBOX_NAME。
- **R30 KEY_SRC unbound**：`set -u` 下分支先于赋值引用；问名分支内自行重算 KEY_SRC/DIR。
- **R31 问答 EOF 安全性**：pass 模式 EOF 回落空值（容器侧随机），yn/general 回落默认；摘要确认 EOF=取消，零变更退出。


## 面板更新插件报网络/权限错误（v11 C6/U1 四步分层排查）

DSH 面板「安装/更新插件」失败时，按以下四步区分根因（工具 `docker exec devbox dsh-plugin-doctor.sh` 一次性输出全部事实）：

1. **registry 连通**：`dsh-plugin-doctor.sh` §4 输出 npmjs/npmmirror 可达性与生效源（`~/.npmrc` 的 registry，来源见 SERVICES.md「依赖源策略」）。不可达 → 配置 `NPM_REGISTRY` 后重启容器。
2. **lock/清单源地址**：检查 `~/.dsh/profiles/web` 内 lock 与 `package.json` 是否残留 `registry.npmjs.org` 硬链（v11 前 bun.lock 曾写死官方源；构建期已改显式镜像源）。有残留 → 删除对应 `node_modules` 重装。
3. **代理变量**：`dsh-plugin-doctor.sh` §1 输出 dsh web 进程环境（NPM_REGISTRY/HTTP(S)_PROXY/NO_PROXY 应随源策略注入）。缺代理 → 检查 compose 的标准 `HTTP_PROXY`/`HTTPS_PROXY` 透传与 `.env`（v12 起 `GH_PROXY` 仅构建期前缀语义，运行期已弃用；GitHub 加速前缀用 `GH_PROXY_PREFIX`）。
4. **错误目标路径**：`dsh-plugin-doctor.sh` §5 从 `/tmp/dsh-web.log` 提取 `EACCES/EROFS/permission denied` 的目标路径——指向**全局 nvm 前缀**（根因①）→ 兜底最小放开：`chown -R dev:dev /opt/nvm/versions/node/*/lib/node_modules/@deepseek-ai`（勿整目录放开）；指向 **profile 目录**（根因③，v11 已加启动守卫自动回收属主/清残留）→ 重启容器后再试。
5. **github: 源插件**（v12-2）：清单中 spec 为 `https://github.com/...`（构建期已固化为前缀+tarball URL）的插件，运行期**不可原地更新**——GitHub 直连不可用时面板点更新会失败，需配置 `GH_PROXY_PREFIX` 重建镜像，SERVICES.md 已对生效环境标注。

分层归因口径：`EACCES/EROFS/Permission denied` = 权限（走第 4 步）；`ETIMEDOUT/ECONNREFUSED/403/404 registry` = 网络或镜像站同步滞后（走第 1/2 步，可回退官方源或稍后重试）；版本不兼容 = 见 maintenance.md《插件兼容口径》。


## 任务完成桌面通知不弹（M33 排查指引）

dsh-web-notification 用的是浏览器 Web Notification API，两个前置条件必须满足：

1. **站点通知权限**：浏览器地址栏锁图标 → 网站权限/网站设置 → 通知 → 允许（Chrome/Edge：`chrome://settings/content/notifications` 加入允许列表）。插件会在首次点击页面时自动申请，若当时点了"拒绝"需到设置里改回。
2. **DSH 页面必须开着**（后台标签页也算，但**完全关闭页面就没有通知载体**——这是浏览器 API 硬限制，插件无法绕过）。若需要页面关闭也能收到提醒，见 usage.md「通知」节（ntfy 推送兜底为可选后续项，当前未集成）。

验证方法：打开 DSH 页（可切到后台）→ 发一条消息等回复 → 应弹出系统通知，标题「🐳 Model Replied」。控制台（F12）不应有 dsh-web-notification 报错。
