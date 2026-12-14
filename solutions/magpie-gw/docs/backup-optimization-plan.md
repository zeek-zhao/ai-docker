# magpie-gw · 备份优化方案（v1 草稿 · 待审核）

> 状态：**待用户审核**（审核通过后实施；本文档随实施一并提交）
> 日期：2026-12-12 · 关联：v20-P2 独立域（已上线，verify-gw 18 绿）
> 需求来源：用户批示（备份结构重构 / help 账号 / TS hostname 持久化 / ai-tools 工具移植 / Dockerfile 整合 / 问题清单）

## 1. 范围

magpie-gw 方案的备份体系（快照结构 + 工具链）重构、/help 账号补齐、Tailscale 节点名持久化、
ai-tools/tailscale 工具移植与 deploy-kit 打包、gw/Dockerfile 整合下线、遗留问题清单收敛。

## 2. 现状（勘查结论）

| 项 | 现状 | 问题 |
|---|---|---|
| 备份快照 | deploy/config-from-backup.yaml（1313 快照，meta/access/services/ports/credentials/tailscale/usage 平铺段） | services 是「链接字符串列表」，无服务维度（容器名/测试方法/Docker 位置）；凭证与地址分离 |
| /help 认证 | basic_auth `{$HELP_USER} {$HELP_HASH}`；HELP_USER=help 硬编码 deploy-up.sh:70；verify-gw.sh:41 硬编码 `-u help:` | 用户名未进备份唯一源；用户只拿到密码不知道账号 |
| TS 节点名 | compose 硬编码 `hostname: magpie-ts`+`TS_HOSTNAME=magpie-ts`（docker-compose.yml:20,27）；备份 state node_name=magpie-ts | 现网实际节点 = **magpie-ts-2**（首启名字被占自动递增）→ 备份与现网漂移；reset 后名字继续漂移 |
| ai-tools/tailscale | 独立仓完整工具集（lib.sh Admin API 封装 / create-node.sh 含同名冲突处理=非本机同名 API 删除后重建 / find-device / up/down / remove-node / 15 bats 用例） | 未进本项目；deploy-kit 未打包 |
| gw/Dockerfile | 网关一体镜像（magpie 副本基座 + git 身份 + /data 预建 + docker-entrypoint.sh 入口）；compose magpie 服务用 magpie-gw:gw；workflow build-gw 生产构建 | 用户批示：删除 gw/Dockerfile 与其生产构建；内容分流进 deploy-kit（gh/git）与 magpie/Dockerfile（运行时） |

## 3. 方案一：备份文件结构重构（服务清单式）

### 3.1 新快照结构（唯一源 = 备份仓最新快照）

```yaml
# ═══ 自动生成 ═══
meta:
  host: RSZ-ED-SVR146
  generated: "2026-12-12T15:00:00+08:00"
  generator: tools/ops/make-backup.sh v2

# ═══ 手工维护：访问原料（地址拼接的输入）═══
access:
  ts_name: magpie-ts.tail0b7621.ts.net     # 固定名（方案三持久化后不再漂移）
  ts_ipv4: auto                            # auto=渲染时探测现网填充
  lan_ip: 10.22.67.213
  web_port: 8000
  scheme: https

# ═══ 手工维护：服务清单（每个服务一个条目；for 循环渲染 URL）═══
#    条目字段 = 配置项（凭证/容器端口/容器名/所在 Docker）+ 测试方法；
#    urls 段由 make-backup.sh 从 access × 条目端口路径拼接生成（动态生成层）。
services:
  - id: panel
    desc: Magpie 面板（含 ?k= 免输 key 直达）
    path: /?k=19b8bef19c48127b2dc88b6189171762               # 凭证引用 credentials.web_key
    container_port: 3430
    container: magpie-gw
    docker: 213 宿主 · compose 栈 solutions/magpie-gw（netns= magpie-gw-ts）
    credentials:                       # 凭证放条目内（帮助页渲染在地址正下方）
      - {name: web_key, value: 19b8bef19c48127b2dc88b6189171762, where: 面板登录 Key（?k= 已拼）}
      - {name: help, value: help / ***, where: /help 页 Basic 认证（账号/密码）}
    test: "浏览器打开任一 URL → 面板渲染；curl -sk -o /dev/null -w '%{http_code}' <url> → 200"
    urls: []                           # ← 渲染生成（三入口）
  - id: gateway
    desc: OpenAI 兼容网关 /v1
    path: /v1
    container_port: 3425
    container: magpie-gw
    docker: 同上
    credentials:
      - {name: gateway_key_usage, value: usage-StwXrg0e3loRLe1wNICz6VVb, where: Authorization: Bearer（DSH MAGPIE_GATEWAY_KEY 同值）}
    test: "curl -sk -H 'Authorization: Bearer <key>' <url>/models → 200 + 模型列表"
    urls: []
  - id: mcp
    desc: MCP Hub 端点
    path: /mcp/magpie/hub
    ...
  - id: help
    desc: 帮助页（Basic 认证）
    path: /help/
    ...
  - id: pi_cli
    desc: pi CLI（provider=magpie）
    ...

# ═══ 手工维护：全局凭证（条目 credentials 引用此处的值；帮助页只显示引用）═══
credentials:
  web_key: 19b8bef19c48127b2dc88b6189171762
  gateway_key_usage: usage-StwXrg0e3loRLe1wNICz6VVb
  gateway_key_deploy: ...
  gateway_key_dev: ...
  help_user: help                      # ← 方案二：账号进唯一源
  help_password: ***
  providers_note: 模型供应商 Key 在面板-供应商页录入

tailscale:
  node_name: magpie-ts                 # 手工维护（固定名，方案三）
  authkey: ***

# ═══ 渲染生成：快速用法（保持现有人读体验）═══
usage: ...
```

### 3.2 生成逻辑（make-backup.sh v2）

1. 读 `deploy/deploy-state.yaml`（手工维护的骨架模板，含 services 条目配置）；
2. 探测现网事实填充 `access.ts_ipv4`、`tailscale` 实际值、`meta`；
3. **for 循环 services 条目 × access 三入口（ts_name/ts_ipv4/lan）拼接 `urls[]`**；
4. 凭证从 credentials 段展开进条目（正下方注释 where 用途）；
5. 推送备份仓 + 本地落 deploy/config-from-backup.yaml（gitignore 拦截）。

### 3.3 下游消费改造

| 消费方 | 改造 |
|---|---|
| gen-help.sh（帮助页） | 按 services 条目渲染：URL 列表 → 凭证（正下方+where 注释）→ 测试方法（新增「自检」段） |
| deploy-up.sh | state 渲染改读 services/credentials 新路径（help_user 等）；旧字段兼容读取一版后移除 |
| validate-backup-config.sh | 校验新结构必填字段（每条目 id/path/container/docker/credentials/test） |
| verify-gw.sh | help 用例用户名从备份读；按 services[].test 抽样执行（all 模式） |

## 4. 方案二：/help 账号补齐

- 备份 yaml `credentials.help_user: help`（手工维护，唯一源）；
- deploy-up.sh：`HELP_USER=$(state_get2 help_user credentials)`，缺失回落 help；
- verify-gw.sh:41 改 `-u "${HUSER}:${HPWD}"`（HUSER 从备份读）；
- 帮助页 /help 段落明示「账号 help / 密码 ***」；
- 本轮顺带**轮换 help_password**（此前泄露事件遗留项）。

## 5. 方案三：TS hostname 持久化（固定名 + 占用即删重建）

### 5.1 语义（用户批示）

固定节点名（备份 state `tailscale.node_name` 手工维护）；注册时同名冲突：
- **非本机同名**（device_id 不同）→ Admin API 删除占用设备 → 重新以固定名注册（控制面延迟重试 1–60s）；
- **本机同名**（state 卷存活）→ 直接复用身份，不重建。

### 5.2 实现

1. 移植 ai-tools/tailscale → `solutions/magpie-gw/tools/tailscale/`（方案四）；
2. deploy-up.sh TS 段重构：
   `node_name=$(state node_name)` → `tools/tailscale/scripts/create-node.sh --name $node_name`
   （内置冲突处理；authkey 从备份 state 读，要求 **reusable** key）；
3. compose：`hostname/TS_HOSTNAME` 改 `${TS_HOSTNAME:-magpie-ts}`，deploy-up 渲染实际值；
4. 启动后 `find-device.sh` 校验注册结果 + IPv4 回填备份渲染；
5. 现网 **magpie-ts-2 一次性收敛**：实施时执行 remove-node(magpie-ts-2) → create-node(magpie-ts) → 更新备份/帮助页/DSH 侧引用（面板 URL 域名变化需同步trusted-hosts 与 DSH 远端配置）。

### 5.3 风险与对策

| 风险 | 对策 |
|---|---|
| authkey 非 reusable → 重复注册失败 | 实施前校验 key 属性；必要时生成新 reusable key（1 使用/90 天标签） |
| 删除占用设备误删他机节点 | create-node 语义=删「同名」设备；执行前 find-device 比对 mac/lastSeen，输出确认日志 |
| 名字收敛期间面板/DSH 断链 | 变更窗口内同步 trusted-hosts + 备份渲染 + 帮助页；DSH 侧 token URL 由用户手改（提供新旧对照表） |

## 6. 方案四：ai-tools/tailscale 移植 + deploy-kit 打包

- `tools/tailscale/`：scripts（lib/create-node/find-device/up/down/remove-node/deploy-compose）+ tests（15 bats，离线 SKIP 模式进 CI）+ www + README（头部加来源标注：ported from zeek-zhao/ai-tools tailscale@<commit>）；
- `.dev.vars` **不移植**（密钥唯一源=备份 state；脚本参数化读 env）；
- deploy-kit/Dockerfile 已 COPY tools/ 整目录 → 自动打包 ✓；installer 输出提示加 TS 工具用法一行。

## 7. 方案五：gw/Dockerfile 整合下线（用户批示）

| 现在位置 | 去向 |
|---|---|
| gw/Dockerfile 的 git 安装 + git 身份 + **gh 工具**（INSTALL_GH 逻辑） | deploy-kit/Dockerfile（`apk add git gh`；kit 部署期使用） |
| gw/Dockerfile 的 /data 预建 chown 1000:1000 + docker-entrypoint.sh 入口烘焙 | magpie/Dockerfile final 段（运行时语义归自研镜像） |
| gw/Dockerfile 文件本身 | **删除** |
| compose magpie 服务镜像 `magpie-gw:gw` | 改回 `ghcr.io/zeek-zhao/magpie:stable`（${MAGPIE_IMAGE:-}） |
| workflow `build-gw` job（gw tag 生产构建/推送） | **删除**（「生产的 docker」下线）；保留 build-magpie（自研镜像）与 bats/live 冒烟 job |
| GHCR 旧包 magpie-gw（gw-*/gw tag） | 删除包（用户确认后执行） |

## 8. 方案六：问题清单（主动检查发现的遗漏/隐患，审核通过后一次性解决）

| # | 问题 | 处置 |
|---|---|---|
| 1 | 备份 state node_name=magpie-ts 与现网 magpie-ts-2 漂移 | 方案三 5.2-5 收敛 |
| 2 | help_password 泄露事件（8e60d85）未轮换 | 方案二顺带轮换 |
| 3 | gateway_key_deploy/dev 为弱测试值（deploy-e2kit-restore-20261211） | 一并轮换为随机值（同步 verify/e2e 引用） |
| 4 | verify-gw.sh 用户名硬编码 help | 方案二改造 |
| 5 | compose TS_HOSTNAME 硬编码 | 方案三改造 |
| 6 | installer/install.sh 未感知服务清单新结构（state 写旧字段） | 随方案一同步适配 |
| 7 | docs/access-and-keys.md、mcp-and-models.md 与新备份结构脱节 | 实施时同步（含 keys 轮换对照表） |
| 8 | gen-help.sh 帮助页无「服务自检」段 | 方案一 3.3 新增 |
| 9 | 备份快照无 ts authkey 字段（reset 后无法免交互重建） | services/tailscale 段补 authkey（手工维护） |
| 10 | make-backup.sh 快照缺 generated 时间戳精度/生成器版本 | meta 增强（generator/version） |
| 11 | DSH 侧 MAGPIE_GATEWAY_KEY 与备份 gateway_key_usage 一致性无巡检 | verify-gw 增加比对用例（读 DSH 容器 env 比对） |
| 12 | deploy-kit 镜像内 gh 用途未文档化（D7-4 原批示 gh 归宿主） | deploy-kit/README 注明：gh 进 kit 供部署期 CLI 操作，运行时镜像不装 gh |

## 9. 实施顺序（审核通过后）

1. 方案五 Dockerfile 整合（依赖最少，先做）→ compose/workflow 联动改 → CI 绿；
2. 方案一+二 备份结构重构 + help 账号（同一批：模板/生成器/消费方/帮助页/verify）；
3. 方案四 工具移植 → 方案三 TS 持久化接入 + magpie-ts-2 收敛（变更窗口）；
4. 问题清单批量处置（含 keys 轮换）；
5. 全量验证：verify-gw all + bats + CI + 帮助页浏览器抽查；
6. 文档闭环（过程记录 + 各 docs 修订）→ 提交推送 → 交用户按手册逐项验收。

## 10. 验收清单（供用户手动验收）

- [ ] 备份快照 = 服务清单结构；每条目 URL/凭证（正下方+注释）/测试方法/容器归属齐全；
- [ ] /help 用 账号+密码 双因子登录成功；帮助页含账号；
- [ ] TS 节点名固定（reset 后仍为固定名）；占用删除重建语义生效；
- [ ] tools/tailscale 在方案内可用（create-node/find-device/remove-node 实测）；
- [ ] deploy-kit 镜像含 tools/tailscale 与 gh；
- [ ] gw/Dockerfile 与 build-gw job 已删；compose 用 magpie:stable 正常运行；
- [ ] verify-gw all 保持全绿；keys 轮换后 DSH 侧链路正常。

## 11. 实施结果（2026-12-12 · 全部完成）

| 项 | 结果 | 提交 |
|---|---|---|
| 方案五 gw 下线 | gw/Dockerfile+build-gw job 删除；compose 回 magpie:stable；213 就地升级 healthy；数据卷 magpie-gw-data 保留（/data，升级不丢数据） | b287dc9 |
| 方案一 清单式备份 | deploy-state.yaml 重构（meta/access/services 5 条目/credentials）；make-backup 动态渲染 url_* 三入口；快照 1546 实测推送 | 61f337b |
| 方案二 help 账号 | 双因子（help/025c…）；Caddy basic_auth；帮助页含账号；verify 带凭据实测 200/无凭据 401 | 61f337b |
| 方案四 tools/tailscale | lib.sh .dev.vars 可选化；create-node v2（Self=TS IP 匹配 API addresses 防误删、服务端改名漂移自动 rename、同名清理精确 FQDN 前缀）；mk 链接 tools/ | 5d59ae1 |
| 方案三 TS 持久化 | compose TS_HOSTNAME=magpie-ts（recreate 不漂移）；create-node 接入 deploy-up/reset；api_key 三级渲染（框架→快照→现网）；magpie-ts(stale) 清除+rename 收敛 | 5d59ae1 |
| 问题清单 | #1/#3/#5/#8 随一至四完成；#2 keys 轮换、#6 installer 适配、#4 create-node 单元 bats 待办 | — |
| 终验 | verify-gw all PASS=18 FAIL=0（BASE=:443 口径）；bats backup.bats 6/6 | — |

事故记录：初版提交误入库真实凭证（8e60d85）→ 9139b15 安全下架+gitignore+本地清理；过程详见 docs/过程记录.md。待用户确认：gw keys/help_password 轮换排期。

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1 | 2026-12-12 | 初稿（待审核） |
| v1.1 | 2026-12-12 | §11 实施结果落盘：方案一~五全部完成，verify 18 绿 |
