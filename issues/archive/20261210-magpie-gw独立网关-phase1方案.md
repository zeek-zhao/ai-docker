> **[已归档 2026-12-11]** 本任务全部落地并合入 main（§14.6 CI 全绿，PR #67）。开放项承接：M7 远端 DSH 接入 → v20 E4（devbox-dsh provider 配置）；R4 pi MCP 深测 → 待办池（低优）；宿主防火墙 443 → 已按端口口径调整免除。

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

## 6. 实施记录（2026-12-10，v1.1）

| 里程碑 | 结论 | 证据 |
|---|---|---|
| M0 | 完成 | orphan 分支 feat/magpie-gw（66dc7cb），迁入 workflows + solutions/devbox + AGENTS.md |
| M1 | 完成 | solutions/magpie-gw/ 四件套（compose/deploy-up/state 模板/glue 拷贝），TS_NODE_NAME 硬校验（611d519） |
| M1.5 | 完成 | magpie-ts 上线 100.91.201.123（devbox-ts peers 可见）；网关 key 401/200 双向验证；补种机制实测必要（70af2de）；卷属主 1000:1000 修复（复用 devbox redeploy 经验） |
| M2 | 完成 | tests/gateway.sh T1–T10 全绿（本机）；tests/MANUAL.md M1–M7；local-ci 扩展 magpie-gw 校验 |
| M2.5 | 完成 | backup 私有仓 magpie-gw/146-gw.yaml + index.yaml 已推送并经 GitHub API 核实；发现并记录 backup-deploy-values.sh 首推 bug（README §5） |
| M3 | 部分完成 | 浏览器实测 M1 面板登录 / M2 插件安装 PASS；M6 脱敏态 on 确认；M3/M4/M5/M7 待用户上游账号操作 |
| CI | validate 全绿 | run 48477584028（detect-env `{}` 污染修复后）；build job continue-on-error 监控 |

### 6.1 实测修正记录
1. serve 模式自动种 key 在「数据卷早于密钥」场景不生效 → deploy-up.sh 启动后显式补种（幂等）。
2. MAGPIE_REDACT env 未被 magpie 原生消费 → glue 接线 `magpie settings set redact on`（幂等，devbox 共用入口不受影响）。
3. detect-env.sh 缺节回传 `{}` 被渲染成字面量污染 .env → g() 空值回落默认 + fixture 补 mounts（顺带修复 devbox local-ci 既有红）。
4. 命名卷属主 root → 1000:1000（首启 mkdir Permission denied），与 devbox v6.5 经验一致。

### 6.2 待办（依赖用户操作）
- M3 上游账号 OAuth（面板→供应商→选账号登录）→ 解锁 M4 真实模型调用与 M6 端到端脱敏抽查。
- M5 MCP 工具调用、M7 远端 DSH 接入（另一台服务器按 README §2 配置）。

## §7 our-free-model 三步接入实测(2026-12-10)

1. 测可用模型:插件探针同步目录(12 free + 大量付费);经网关 `/v1/models` 与逐模型 chat 探测(/tmp/gw-probe.log),共 24 个 free id。
2. 添加可用模型:`magpie model name` 为 10 个可用模型起友好别名(free-*);`/v1/models` 随之 populated(23 条)。注意:别名仅显示用,路由必须用规范 id `our-free-model/<原id>`。
3. 逐模型测试(网关 3425,gateway key,max_tokens=8 "reply OK"):
   - ✅ 可用(10): kilo-auto/free, liquid/lfm-3-1.7b:free, meta/muse-ember-1.1:free, nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free, nvidia/nemotron-3.5-lightning:free, nvidia/nemotron-3-ultra-550b-a55b:free(慢~3min), nvidia/nemotron-3.5-super-vl:free, openrouter/free, recursive/flint-v1.1:free, reflection/beam-contributor
   - ❌ 上游免费额度耗尽(8): deepseek-v4.1-flash-free, iceman-free, nemotron-3.5-super-vl-free, big-pickle, flint-v1.1-free, hy4-flash-free, mimo-v2.6-flash-free, nemotron-3.5-lightning-free, seaglass-alpha-free, subq-savant-1.4-free(额度恢复后可复测)
   - ❌ 地区限制:muse-ember-1.1-free(not available in your country)
   - ❌ 无响应(2,180s 超时): google/gemma-4-31b-it:free, scaledown/toolcall:free
   - 通道机制:控制台渠道登录(匿名 Zen/Kilo 免登录)已生效,端点可用;`*-free` 简名通道与 `vendor/...:free` 通道是不同账号池,额度独立。

## §8 需求追加 v2(2026-12-10,8 条,待落地)

| # | 需求 | 落地要点 | 状态 |
|---|---|---|---|
| R1 | HTTPS 强制 | 引入 Caddy 反代(容器加第三服务 `caddy`),自动签发;仅暴露 443,80 仅作跳转/提示 | 待实施 |
| R2 | HTTP 提示页 | HTTP 命中时返回说明页:账号/Key 在哪里找(deploy-state.yaml credentials 节)、服务用法、HTTPS 三地址 | 待实施 |
| R3 | 镜像策略 | 各 solution 各自 workflow 构建镜像;基础镜像 mirror 化(GHCR 私有 mirror + 拉取加速) | 待实施 |
| R4 | 命令行测试工具 | 引入 CLI 工具直连测试 MCP 与模型;候选:pi(派,badlogic/pi-mono)、mcp-cli;**待用户确认选型** | 待确认 |
| R5 | 访问三地址(仅 HTTPS) | 同时提供:宿主机 IP、TS IPv4(100.91.201.123)、TS 域名(magpie-ts);一律 https:// | 待实施 |
| R6 | HTTPS 首页说明 | 默认 HTTPS 页(或网关首页/静态说明页)提供 MCP 配置、模型配置使用说明 | 待实施 |
| R7 | 供应商插件「测试模型」按钮 | 插件添加时提供测试按钮,点击列出可用模型并仅勾选可用项(our-free-model 探测逻辑复用,GUI 侧待评估) | 待实施 |
| R8 | Key 统一管理策略 | 网页 Key / 网关 Key / 模型 Key / MCP Key 统一管理文档:命名、测试 vs 正式区分、轮换流程;随 deploy-state.yaml credentials 节持续更新 | 待实施 |

### 待确认问题
1. R4 选型:「派」是否指 pi(badlogic/pi-mono)?若是,以 pi CLI 直连网关 + MCP 测试;若指其他工具请指名。
2. R1 证书:TS IPv4 无域名无法公共 CA 签发,拟用 Caddy internal CA(自签,浏览器需信任一次)或仅 TS 域名走公共 CA;IP 走自签。是否接受?

## §9 R1/R2/R5/R6 落地记录（2026-12-10）

**实施**：compose 新增第三容器 `caddy`（network_mode: service:magpie-ts，与网关同 netns，上游 127.0.0.1:3430/3425）；宿主经 magpie-ts 服务发布 80/443(+udp)；`caddy/Caddyfile`：
- `:80` → R2 提示页（账号/Key 位置、三地址、用法）
- `:443` → 仅 HTTPS：`/v1/*` 反代网关、`/help` R6 说明页（MCP/模型配置）、其余反代面板
- 证书：`tls internal`（Caddy 自签 CA，卷 caddy-data 持久化）；站点显式声明三地址：宿主 IP、100.91.201.123、magpie-ts
- deploy-up.sh 增加 CADDY_IMAGE 渲染；deploy-state.yaml.example 增加 images.caddy_image

**实测**（R5 三地址）：
| 地址 | 结果 |
|---|---|
| https://100.91.201.123（TS IPv4） | ✅ 面板 401(需 key)/help 200/v1 网关通（宿主与独立容器 peer 双验证） |
| https://magpie-ts（TS 域名） | ✅ 同上（tailnet 内 MagicDNS） |
| https://10.22.67.213（宿主 IP） | ⚠️ 本机回环可达（openssl 全链路 200）；**外部 peer 超时 —— 宿主防火墙未放行入站 443/tcp+udp** |

**遗留（需运维/宿主权限）**：放行宿主入站 443 TCP+UDP（防火墙在会话权限之外）；放行后三地址即齐。

## §10 端口口径调整 + 剩余需求落地（2026-12-10，R3/R4/R7/R8 · 全部完成）

### 端口口径（用户批示）
- 宿主防火墙不放行 443 → **本地入口 = http://127.0.0.1:8000**（compose 仅发布 `127.0.0.1:8000:8000`，免 TLS，Caddy `:8000` 站点）
- **外部一律走 TS**：`https://100.91.201.123` / `https://magpie-ts`（netns :443 由 Caddy 监听，TS 网内直达，宿主 80/443 不再发布）
- 实测：8000 面板 401(需 key)、`/v1/models` 200；TS 双地址 panel 401 / help 200 不变 ✅

### R3 镜像策略
- mirror-sync.yml 新增 `sync-caddy` job：`caddy:2 → ghcr.io/zeek-zhao/caddy:{2,2-<日期时分>}`；push paths 增加 `solutions/magpie-gw/**`
- compose `CADDY_IMAGE` 默认改为 GHCR mirror；本地已先行 `docker push` 补齐 `ghcr/zeek-zhao/caddy:2`（digest c28da56a…）供部署使用

### R4 pi 命令行测试工具
- `pi-coding-agent` 0.73.1（badlogic/pi-mono）装于 magpie-gw 容器（npm -g，需 root；容器重建后需重装，配置 `/config/home/.pi/agent/` 持久于卷）
- `~/.pi/agent/models.json` 自定义 provider `magpie`：baseUrl `http://127.0.0.1:3425/v1` + gateway_key，内置 3 个可用模型
- 实测：`pi -p --provider magpie --model our-free-model/kilo-auto/free "reply OK"` → ✅ 返回 OK（MCP 深测待扩展：pi 生态有 MCP 扩展可后续 `pi install`）
- ⚠️ 教训：npm 包 `@mariozechner/pi` 是无关包(bin=pi-pods)，正确包名 `@mariozechner/pi-coding-agent`

### R7 插件「测试模型」按钮
- 决策：gateway 模式无 GUI，按钮不可用 → **CLI 等价实现** `solutions/magpie-gw/tools/test-models.sh`：列 `/v1/models` 全部 our-free-model 并逐个 max_tokens=8 探测
- 实测：10/23 可用（与 §7 一致；8 个额度耗尽待恢复、1 地区限制、2 无响应、2 属其他通道）；误判教训：响应含 reasoning_content 时 content 在 200 字符截断之后 → 改判据 `finish_reason`

### R8 Key 统一管理
- `docs/key-management.md`：五类 Key 分类/存放/入库红线、test-/prod- 前缀与轮换周期、gateway_key 轮换四步流程、泄露处置、访问口径
- `/help` 与 ：80 提示页均链接该文档

### 验收汇总
| 项 | 结果 |
|---|---|
| 本地 http://127.0.0.1:8000 | ✅（仅回环） |
| TS https://100.91.201.123、https://magpie-ts | ✅ |
| 宿主 443 外部 | ❌ 防火墙不放行 → 按批示不再需要 |
| test-models.sh | ✅ 10/23 |
| pi → 网关 → 模型 | ✅ |

## §11 局域网共享 10.22.67.213:8000（三次批示 · 2026-12-10）

- 出网口探测：`ip route get 223.5.5.5` → **eno1（10.22.67.213/24）**，唯一可出网网口（baidu/bing 均通）。
- compose：8000 发布改全接口 `8000:8000`；`MAGPIE_ALLOW_IPS` 增加宿主网段 `10.22.67.0/24`。
- Caddyfile：:8000 站点改 `https://127.0.0.1:8000, https://10.22.67.213:8000`（Caddy 同端口不能混 http/https，本机入口同为 https）。
- **根因与修复**：裸 IP 访问时客户端不发 SNI（RFC 6066），Caddy :8000 无默认证书 → 握手 `internal error`（宿主本机 curl 亦失败、openssl s_client 带 SNI 伪通过，极具迷惑性）；全局加 `default_sni 10.22.67.213` + `fallback_sni` 后修复。
- **Windows 真机验证**：`https://10.22.67.213:8000/` → 面板 401（需 web_key）；`/v1/models`（带 gateway_key）→ 200 ✅。TS 双地址不受影响（443 仍 200）。
- 地址口径终版：本机/局域网 `https://10.22.67.213:8000`（自签，浏览器信任一次）；外部 TS `https://100.91.201.123`、`https://magpie-ts`。

## 10.9 方案 v2 结构化落地记录（2026-12-10 第二批，commit 51f0948）
| 项 | 结论 |
|---|---|
| ① 目录梳理 | 部署内容统一 `solutions/magpie-gw/deploy/`（渲染器纯 bash `state_get2`，去 python 依赖）；方案根级 `deploy.sh`（up/down/status/test/backup） |
| ② 部署目录 | `deploy/deploy-up.sh` + `deploy/deploy-state.yaml.example`；真实 state 入 deploy/（gitignored） |
| ③ BATS | `tests/{compose,render,live}.bats` + `run-tests.sh` 报告；真机 13/13 绿（tests/out/report-20261210-174804.txt） |
| ④ 备份 | `tools/make-backup.sh` → `deploy/backup-<日期>.yaml`（地址/端口/网段/各 Key/用法示例） |
| ⑤ 文档 | `docs/access-and-keys.md`、`docs/mcp-and-models.md`；README 重写；/help 与 :80 提示页同步 |
| ⑥ CI | `.github/workflows/magpie-gw-tests.yml`（离线 BATS，SKIP_LIVE=1）；run 48518494784 success |
| 排障1 | 容器重建后 `/data/our-free-model/service.lock` 陈旧 pid 阻塞 standalone 按需拉起 → deploy-up.sh 启动后幂等清除（pid 非 standalone 进程才删） |
| 排障2 | magpie 网关本体对 /v1 不强制鉴权（任意/无 Bearer 均放行，容器内直连 3425 实测）→ Caddy 入口强制 `Bearer gateway_key`（错误/缺失 401，实测生效）；netns 内直连 3425 不经 Caddy，仅容器内可达，风险可控 |

## 10.10 v3 批示落地记录（2026-12-10 晚，commit b49fb57）
| 项 | 结论 |
|---|---|
| ① 稳定版 | magpie-gw 已用 stable；mirror-sync 每夜抓最新稳定 release → 推 `<ver>` + `<ver>-<日期>` + `stable`（stable 恒指最新）；清理 job 仅保留最近 3 个版本化 tag（GHCR API，权限不足告警）；deploy.sh upgrade 滚动升级 + 健康检查 + 回滚提示（数据卷/TS 身份卷保留，中断约 10-20s） |
| ② 三把网关 Key | gateway_key_deploy/usage/dev（deploy-/usage-/dev- 前缀）；Caddy 入口正则任一命中放行；实测三 Key 200、错误/缺失 401 |
| ③ 地址与路由 | 移除 https://127.0.0.1:8000 站点；/mcp/* → 3425（强制鉴权，405=hub 对 GET 的正常响应）；/me、/?view=plugin-usage 走面板；主口径 TS IPv4；排障：Caddyfile header_regexp 必须双引号 + not 前缀（单引号会拆词、漏 not 会反向放行） |
| ④ 备份 | make-backup.sh 直推 zeek-zhao/backup → magpie-gw/<主机短名>-<YYYYMMDD-HHmm>.yaml（RSZ-ED-SVR146-20261210-1834.yaml 实测）；PAT 在 ~/.config/magpie-gw/backup.token（仅本地） |
| ⑤ deploy-kit | deploy-kit/{Dockerfile,installer/install.sh,README}；交互配置→真实+样例配置→compose 拉起→回填 TS IP；镜像 ghcr/zeek-zhao/magpie-gw-deploy-kit:20261210 已推（宿主用法见 README）；CI 加构建 job |
| 测试 | 17/17 绿（report-20261210-184137.txt） |

| CI 收尾 | deploy-kit-image 首跑 403：包由 PAT 本地首推、未关联仓库，GITHUB_TOKEN 无权 → DELETE 该包后 workflow_dispatch 重跑（run 48529251870）bats+deploy-kit-image 双绿；现 tags=latest/<run_number>，README 改用 :latest |

## 10.11 deploy-kit 一键部署实测排障（2026-12-10 晚，目标机 214 未达，实际在 213 复测）
**关键事实**：机器注册表「214-Jenkins」实际落到 .213（RSZ-ED-SVR146），/etc/hosts 无 .214 记录，214 不可达 → 一键部署改在 213 的独立目录 /home/jenkins/magpie-gw-deploy 用 kit 镜像实测。实测过程暴露 7 个缺陷并已修复：

| # | 缺陷 | 修复 |
|---|------|------|
| ① | installer 把 state 写到 /work 根，deploy-up.sh 找 deploy/deploy-state.yaml | installer 改为写入 deploy/ |
| ② | 容器 root 写文件 → 宿主普通用户不可改 | 落位后 chmod -R a+rwX |
| ③ | 管道应答（非 tty）错位写入 state | 交互应在真实 tty；文档注明 |
| ④ | deploy-up.sh 硬校验节点名 == magpie-ts | 改为前缀匹配 magpie-ts* |
| ⑤ | installer 收集 LAN_IP 却未入 state/Caddyfile | state 增 meta.lan_ip，渲染器读取 |
| ⑥ | Caddyfile 硬编码 213 的 LAN IP/TS IP/主机名 | 模板化 {{LAN_IP}}/{{TS_IPV4}}/{{TS_HOST}}，deploy-up.sh 渲染（先拉 ts 取真实 IP/主机名） |
| ⑦ | compose 挂载 ./magpie 但 installer 未复制 glue → 容器循环崩溃 cannot open docker-entrypoint.sh | Dockerfile COPY magpie/，installer cp -r |

另两个运维注意点：tailnet 重名自动加 -N 后缀（magpie-ts-214 实际注册为 magpie-ts-1），须回填真实主机名；fresh data 卷被 1000 以外 uid 首挂会 root 属主 → magpie(1000) mkdir /data/plugins Permission denied，`docker run --rm -v vol:/data alpine chown -R 1000:1000` 修复。

**213 现状**（/home/jenkins/magpie-gw-deploy，kit 流程+手工修复后）：三容器 healthy；LAN https://10.22.67.213:8000（wrong key 401 / usage key 200）；TS https://100.125.140.8（=https://magpie-ts-1，wrong 401 / auth 200 / help 200）。注意：原 TS 节点 magpie-ts(100.91.201.123) 身份卷在排障中被删，旧地址失效，新口径见上。

## 10.12 v4 六点批示落地 + /v1/models 空根因修复（2026-12-10 深夜）
**六点批示（m13265）落地**：①文档示例通用化（213→110.242.68.66，TS 占位）②backup 仓集成（gh token 四级解析 env→deploy/backup.env→~/.config/magpie-gw/backup.token→交互；容器预装 gh+git 身份 zeek.zhao）③完成输出拼接好的完整面板 URL `https://<TSIP>/?k=<web_key>` ④tools/test-models.sh / test-mcp.sh（可自填 URL，默认 TS IPv4）⑤docs/upgrade-strategy.md（stable/版本 tag/留3版/仅重建 magpie 容器/回滚）⑥备份仓 magpie-gw 目录清空重推 ✅。

**/v1/models 空根因与修复（commit 195c9e8 + 710b6f3）**：
- 现象：一键部署后 gateway 0 models。旧机制 MAGPIE_CONSOLE_AUTO=1 由 glue 预启动 managed-runner → runner 持锁，宿主（magpie serve）判定「内置服务正由另一个 Magpie 进程运行」，面板/CLI 均无法打开控制台，discovery 恒 0。
- 修复：AUTO=1 语义改为「仅写 plugin options（port 18900/consolePort 18990/dataDir /data/ofm-console），托管服务由宿主懒启动」（AUTO=2 保留 glue 自启仅调试）；Caddy 增 `/console/* → 127.0.0.1:18990` 反代（两个站点），控制台一次性链接把 `http://127.0.0.1:18990/#login=…` 前缀替换为 `https://<TSIP>/console/#login=…` 即可。
- 实测：面板供应商页启用 Our Free Model → 宿主懒启动托管服务 → **/v1/models 23 models**；`kilo-auto/free` 真实出话 "OK"（其余匿名通道 quota 报错为上游行为）；/console/ 401（待 token，正常）。
- ghcr 推送：本地 PAT 无 write:packages → 由 CI deploy-kit-image 完成（run 48558957679 双绿，tags latest/<run_number>）。

## §12 214 一键部署 + 七点批示落地 + 插件 upstream 缺陷修复（2026-12-11）

### 12.1 七点批示（m13844）落地
| # | 批示 | 落地 |
|---|------|------|
| ① | workflow 前缀「解决方案」 | 两个 workflow name 均改为「解决方案 · …」 |
| ② | workflow 补 magpie 镜像构建上传 | CI 增 build-magpie job（ghcr/zeek-zhao/magpie:tag） |
| ③ | 部署完成输出三份完整 URL | installer 输出 面板×3（TS 域名/TS IPv4/出口 IP，均拼 ?k=web_key 可点击） |
| ④ | 备份配置含 MCP 等服务链接 | make-backup.sh services 段：面板/v1/mcp hub/help/控制台全链接 |
| ⑤ | 只保留一键部署 | 删 deploy-kit 内本地部署内容；文档同步 |
| ⑥ | TS token 与 gh token 环境变量传入 | TS_AUTHKEY / BACKUP_TOKEN（GH_TOKEN）env 注入，不再交互问；核对其余配置均自动生成或可交互回车默认，无其他必填 |
| ⑦ | 214 部署 | jenkins/123456@10.22.67.214，目录 /home/jenkins/magpie-gw-deploy |

### 12.2 214 部署过程实测缺陷与修复（v5 kit，均已入库）
| # | 现象 | 根因 | 修复 |
|---|------|------|------|
| ① | kit 镜像跑旧 v4 逻辑 | ENTRYPOINT=/kit/installer/install.sh，覆盖挂载须挂此路径 | 文档 + docker run 命令修正 |
| ② | caddy mirror 拉取 unauthorized | ghcr 私有包匿名不可拉 | CADDY_IMAGE=caddy:2 env 兜底 |
| ③ | magpie 容器循环重启 Permission denied | fresh 命名卷 root 属主 | deploy-up.sh 增卷属主初始化（alpine chown 1000:1000） |
| ④ | TLS 握手 internal error | Caddyfile default_sni 硬编码 .213 | 模板化 {{LAN_IP}} |
| ⑤ | /v1/models 恒空 | glue v5 把 OFM options 写入包进 AUTO=2 条件 | AUTO>=1 均写 options |
| ⑥ | runner「数据目录被占用」 | 容器重启后陈旧 service.lock | 预启动前 rm -f service.lock |
| ⑦ | 模型列表有但未登录态 | fresh 卷无 OFM 登录 | 从 213 迁移 logins.json / our-free-model-owned.json / plugin-auth.json（chmod 600） |

### 12.3 插件 upstream 缺陷（403/404）定位与修复（patch-ofm-plugin.sh，幂等）
- **缺陷A（HTTP 403「内置服务管理请求失败」）**：vendor live-service.mjs `attachLiveService` 返回对象缺 `base` 字段；managed-runtime `attachedCommand` 以 `origin: state.base` 发请求 → header 变字符串 `"undefined"` → 服务端 management.mjs structuralRejection 判「非本机同源来源」→ 403。修复：返回对象补 `base,`。
- **缺陷B（HTTP 404「模型不存在、没有可用账号」）**：`admit` 走 channels/rpc model.list/account.list，standalone 服务这两个 RPC 恒返回空 → admit 恒 false。修复：改用 attach 时缓存的 `session.routable`（含去 provider 前缀映射）判定。
- 定位手段：给 vendor packages/standalone/management.mjs 403 分支注入请求头日志（/tmp/rejdbg.log）抓到插件实际请求 origin=undefined、auth=Bearer ofm-…。
- 验证：`our-free-model/kilo-auto/free` 与 `meta/muse-ember-1.1:free` 经 https://10.22.67.214:8000/v1/chat/completions（usage key）均 200 出话。
- 持久化：deploy-kit/installer/patch-ofm-plugin.sh（幂等、node --check 校验），install.sh 在 up -d 后自动执行并重启 magpie 容器。upstream 应上报 mu-zi-lee/magpie-our-free-model。

### 12.4 214 最终口径
- 面板：TS 域名/IPv4（https://magpie-ts-1 或其 IPv4 /?k=web_key）+ LAN https://10.22.67.214:8000（自签需信任）
- 网关 /v1、/mcp/magpie/hub、/help：TS 主口径，Bearer gateway_key_usage
- 一键重装：kit 镜像 + installer 覆盖（/home/jenkins/kit-overrides/installer/）+ TS_AUTHKEY/BACKUP_TOKEN env

### 12.6 CI build-magpie-image 红灯修复（2026-12-11）
- 现象：run 48597294311 job build-magpie-image 失败，buildx 报 `/config/magpie/plugin-sources.yaml` 与 `/tools/build/plugin-version-match.sh` not found。
- 根因：magpie/Dockerfile 的 COPY 以 solutions/magpie-gw 为构建上下文，但方案目录缺 tools/build/{gen-magpie-plugin-list,plugin-version-match}.sh 与 config/magpie/plugin-sources.yaml（v5 批示②新 job 首跑暴露）。
- 修复：commit 817d3ed 从 devbox 方案复制同版本支持文件；重跑 run 48600893849 ✅ success。全 workflow 绿：deploy-kit-image / bats / build-magpie-image 均通过。

## §13 优化轮（v6 · 2026-12-11，批示：全部落地，#8 按指纹口径）
| # | 项 | 落地 |
|---|---|---|
| 1 | patch 脚本健壮性 | 锚点校验本已存在；补 --smoke 冒烟（重启+health 探活 15×6s）；修真 bug：docker exec 缺 -i（补丁B stdin 进不去，fixture 测试暴露） |
| 3 | healthcheck | caddy 服务补 healthcheck（wget spider :8000），compose 三服务全覆盖 |
| 4 | 共享文件 | devbox/magpie-gw 三对构建支持文件加双向同步注释 + CI sync-check job（cmp hash） |
| 5 | tests/out | run-tests.sh 自动保留最近 3 份报告；存量清理至 3 份 |
| 6 | deploy/runtime 拆分 | **评估后不做**：运行时产物均已 gitignore，路径重构破坏 214 现网布局，收益低 |
| 7 | 部署冒烟 | workflow_dispatch 输入 smoke_url + 仓库 secret MAGPIE_SMOKE_KEY（未配置时提示），自包含 curl 断言：models/chat/SSE |
| 8 | 编译缓存（指纹口径） | 输入指纹 = sha256(插件清单源+gen/version-match 脚本+Dockerfile)+magpie 版本；与 ghcr stable 镜像 label（crane mutate 注入）比对，全部一致才跳过编译，任一变化全量重建（插件清单仍动态生成最新兼容版） |
| 9 | 失败通知 | mirror-sync 加 notify-failure job：schedule 失败自动建/更新巡检 issue |
| 10 | reusable workflow 拆分 | **评估后不做**：四个 job 形态差异大（crane copy/docker build/lock 回写），抽象收益低于风险；维持单文件+分区注释 |
| 11 | 负路径用例 | live.bats 增 4 例：HTTP80 提示页/未知模型404文案/SSE data+[DONE]/finish_reason=stop |
| 12 | patch fixture | 新增 tests/patch.bats + fixtures/*.anchor.mjs：首跑打上/重复幂等/锚点缺失 fail-loud 三场景（213 实跑 3/3 绿） |
| 13 | JSON 输出 | test-models.sh JSON_ONLY=1 输出逐模型 JSON 行（model/status/latency_s/message） |
| 14 | compose 校验 | compose.bats 已有 config -q；补「三服务 healthcheck 齐全」用例 |
- 验证：两 workflow YAML 解析通过；全脚本 bash -n 通过；patch.bats 3/3 绿；214 实机 patch 幂等+smoke OK。

## 14. 合主线记录（2026-12-11）

### 14.1 背景
feat/magpie-gw 领先 42 commits；origin/main 已完成 v19 仓库重构（一目录一工作流、magpie 镜像构建权威归 devbox 方案、develop/** 布局），与 feat 为无关历史，采用 `git merge origin/main --allow-unrelated-histories`。

### 14.2 冲突解决（14 个 add/add）
| 文件 | 决策 | 理由 |
|---|---|---|
| .github/workflows/mirror-sync.yml | main v19 版为基 + 移植 feat 3 能力 | v19 权威口径：magpie 镜像 tag 推送主通道收敛 mirror-sync（devbox 方案） |
| .github/workflows/local-ci.yml、.gitignore、AGENTS.md、develop/**×4、solutions/devbox/README.md | 取 main | v19 重构版为准 |
| 共享三文件（config/magpie/plugin-sources.yaml、tools/build/gen-magpie-plugin-list.sh、plugin-version-match.sh） | 取 feat 注释版 | 与 main 实质内容逐行 SAME（仅差共享注释）；两侧 hash cmp 一致，CI sync-check 可过 |

### 14.3 移植到 mirror-sync（main 版）的能力
1. **sync-caddy job**（v5/R3 批示）：caddy:2 → ghcr mirror，push 触发 paths 追加 solutions/magpie-gw/**。
2. **notify-failure job**（v6 #9）：schedule 失败建/更新巡检 issue；needs 改为 [sync-tailscale, sync-caddy, build-magpie, update-lock]。
3. **输入指纹缓存**（v6 #8）：移植到 main 版 build-magpie，路径改 devbox 侧（plugin-sources.yaml + gen/version-match 脚本 + devbox/magpie/Dockerfile）+ 动态最新版本；ghcr stable 镜像 label 全一致才跳过；推送改 ci-src + crane mutate 注 input-fingerprint label 后出 stable/版本-日期两 tag。

### 14.4 magpie-gw-tests.yml 对应调整
build-magpie-image job **降级为 build-magpie-verify**：只 build+load+冒烟（含 MAGPIE_WEB_KEY），**不推任何 ghcr tag**——避免与 mirror-sync 推同名 magpie:stable 互相覆盖；镜像正式 tag 唯一主通道 = mirror-sync。

### 14.5 合并后状态
- 全部冲突标记已清零（grep 复核）；两 workflow YAML 解析通过。
- 合并提交作者：zeek.zhao <zeek.zhao/zeek.zhao@foxmail.com>；推送 feat/magpie-gw 后由 CI（local-ci）验证，再走 PR 合 main。

### 14.6 合并后修复与 CI 验证（2026-12-11）
1. `907cfe2`：上游 stable 版本解析加 `github.token` 认证（CI runner 匿名 API 限流导致 build-magpie-verify 失败；mirror-sync 同步加固）。
2. `c1af652`：build-magpie-verify 的 upstream step 降级重写时 grep 正则引号损坏 → 自 mirror-sync 正确版整段移植（bash -n + YAML 双校验）。
3. 合并后 CI run：bats / sync-check / deploy-kit-image / build-magpie-verify 全部 success ✅（commit c1af652）。

### 14.7 合并后 mirror-sync 收尾（2026-12-11）
- main 推送触发 mirror-sync：build-magpie（含指纹缓存移植版）✅、sync-tailscale ✅、update-lock ✅；仅 sync-caddy 403——ghcr caddy 包系此前本地 PAT 手工首建，未授权仓库 GITHUB_TOKEN。
- 处置：删除 caddy 包（API 204）→ workflow_dispatch（skip magpie/tailscale）重跑 → sync-caddy success，包由 GITHUB_TOKEN 首建自动关联仓库（caddy:2 + caddy:2-20261211-0237），nightly 后续不再 403。
- main 现状：631d44f（merge，作者 zeek.zhao）之上已有他人后续提交（e3dac35 devbox-dsh verify 探针修复，非本轮范围）。
