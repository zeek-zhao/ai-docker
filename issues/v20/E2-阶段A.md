# E2 阶段A：magpie-gw + magpie-ts + devbox-stack 首秀

| 条目 | 内容 |
|---|---|
| 状态 | **completed**（2026-12-11 20:2x，main=c7947bc 波次全绿；验收①–⑤见执行记录） |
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
| 2026-12-11 18:52 | E2-A2/A3/A5 完成：feat/devbox-dsh-app 全工作流首度全绿（9b61668：ssh/ts/dsh/stack-ci/gw 五绿）。A5 devbox-stack-ci 六连根因实锤修复——① runner apt bats 403（微软源）→npx；② npm 全局 EACCES exit 243→npx；③ gw e2e 入口单 token exec→CMD 覆盖形态；④ MAGPIE_WEB_KEY 链路断裂（.env 只写 WEB_KEY→magpie 自生成临时 key→401）→config.sh 补映射；⑤ magpie 最短 key 16 实锤→WEB_KEY 守卫+fixture 加长；⑥ Stack 页 /kit 内路径 docker.sock 宿主解析为空目录→资产经 ${WORK} 中转。另：busybox wget 跟随 303→/ 无 cookie 得 401（探针断言首轮 303）；curl -L 不回放 Set-Cookie（gw e2e 两段式 cookie jar）；镜像预建 /data 归主 1000:1000（全新命名卷 mkdir EACCES）。Merge→main 后 A6（213 只读抽查实栈）执行 | CI 全绿 ✓；待 merge |

### 执行记录 · main 合并波次与 push-kit 修复（2026-12-11 19:0x，Asia/Shanghai）

- **PR #69 已合并**：main = a86285c（merge 提交身份 zeek.zhao <zeek.zhao@foxmail.com>）；PR checks（3df8015）五工作流全绿。
- **a86285c main 波次**：ssh/ts/gw/dsh/mirror-sync 五工作流全部 success，镜像 tag 均已落 ghcr（gw-a86285c / dsh-61c873dd3ee9 等，包版本时间 10:50–10:57 可查）；**仅 stack-ci push-kit 失败**。
- **push-kit 失败根因与修复（两轮）**：
  1. 首症：逐 tag `docker push` 在 devbox-stack 包首次创建时被 ghcr 拒绝（denied），残留一个无 tag 孤儿版本；gw/ts/dsh 因包早已建好未触发。修复 a8576bd：改 `docker/build-push-action@v6` 单次原子多 tag 推送（与 gw 同模式）。
  2. 复症：build-push-action 的 `context: solutions/devbox-stack` 使 Dockerfile 的仓库根相对 COPY（stack-page/、installer/、magpie-gw/docker-compose.yml 等）全部 not found。修复 f74b39d：context 改回仓库根 `.`。
- **A6 213 只读抽查（合并后）**：生产栈 5 容器全部 healthy——gw 栈（magpie-gw:gw / caddy:2 / tailscale:latest，约 09:45 起跑于 ghcr 镜像）+ devbox 栈（magpie / tailscale，7 小时）；web 面板凭证有效（exec magpie-gw-caddy wget 3430 首响应 303，busybox 跟随重定向到 / 的 401 属探针口径问题，非故障）。state 文件 solutions/magpie-gw/deploy/deploy-state.yaml 与容器 env MAGPIE_WEB_KEY 一致（tail 171762）。
- 待确认：f74b39d 波次 stack-ci push-kit 结果（运行中）。

### 执行记录 · E2 验收收口（2026-12-11 20:0x，Asia/Shanghai）

- **packages 清理清单：按需求方批示挂起**（不删除；清单已列，含 ~170 旧包、public→private 建议、devbox-stack 无 tag 孤儿版本 1 个）。
- **④ 213 实栈登录+聊天**：浏览器 MCP（agent-browser，会话 e2b-b2fc52df74e9）经 https://10.22.67.213:8000（自签证书已确认继续）登录面板成功（magpie v0.1.6193），全导航/供应商页正常：Our Free Model 已登录、23-24 模型。聊天一轮经 :8000/v1 全链路（caddy Bearer 门禁→:3425 网关→上游）请求/响应均达——上游 Our Free Model 返回「Free usage limit reached」（当日免费额度耗尽，属外部配额非栈故障；当日早些 CI e2e 聊天轮次与 v17 时期均有成功对话佐证）。截图：issues/v20/assets/E2-213-{usage,providers}.png。
- **⑤ GHCR 时间 tag 保留 3**：首查 dsh/ts/gw 各余 12–23 个时间 tag——**GC 静默失效双根因**：
  1. 仓库 GITHUB_TOKEN 只有 docker 推拉权限，访问 user 命名空间包 REST API（列表/删除）一律 403——gw gc-gw、stack gc-kit 的 GITHUB_TOKEN 全部 no-op；ts/dsh/ssh 的 retention/缺失同理。修复：仓库 secrets 新增 **REGISTRY_PAT**（owner user PAT），gw/stack GC、dsh/ssh retention、ts 新增 GC 步骤全部切换（提交 6e49ec5）。
  2. **jq 1.6 `(x // [])[]` 误求值 bug**：候选数错报 3/21（受保护版本数虚高）→ GC「无需回收」静默漏删。修复：gc-tags.sh 候选筛选改 python3 实现（含分页合并），bash -n + 实跑验证。
  3. 立即回收结果（user PAT 带外执行）：dsh 18 候选删 15、ts 21 删 18、gw 9 删 6；终态 devbox-dsh/ts/stack 时间 tag 2 个、ssh 无时间 tag（按设计仅 rolling+hash）、**magpie-gw 5 个（其中 3 个挂在 gw-v 版本锚点版本上，锚点保护优先，符合设计）**。
- **策略统一说明**：tag-retention.sh（dsh/ssh 用，豁免时间 tag）与 gc-tags.sh（版本基回收）并存；gw/ts/dsh/stack 统一走 gc-tags.sh 版本基口径，ssh 保留 family retention（单 manifest 多 rolling 别名结构）。

- **CI 波次终态（c7947bc，12:0x–12:17 UTC）**：ts build ✓（GC 步骤 REGISTRY_PAT 实删 3 版本——修复后 CI 端到端验证 ✓）、ssh ✓、dsh ✓（validate+build 双绿，9 分钟）、gw/stack-ci/mirror-sync（6e49ec5 波次）✓。验收①–⑤全部达成，E2 阶段 A 关闭。
