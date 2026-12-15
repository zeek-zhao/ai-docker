# GAP-REQ-005 devbox-ts 差距与待办
> v23 路径注记（2026-12-15）：本件为历史勘查/登记文档，正文保持原状；文中旧顶层路径按 v23 结构整理映射（规范类收 docs/规范/，方案类收 docs/方案/ 四件套）；未改写的简写引用以行文语境为准。


> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。
> 来源：原 docs/GAP-REQ-005-devbox-ts-差距与待办.md（v22 整改阶段一迁移并更名，2026-12-15）
> 文件名随 v22-GW 契约轮同步改名：docs/GAP/GAP-005-devbox-ts-差距与待办.md → docs/GAP/GAP-005-devbox-gw-差距与待办.md（git mv 保历史，2026-12-15 feat/v22-gw-contract）；正文旧名以本注记为准。

| 条目 | 内容 |
|---|---|
| 文档编号 | GAP-REQ-005（配套 REQ-005 设计文档 v1.1） |
| 方案目录 | `solutions/devbox-ts/` |
| 版本 | v1.2 |
| 日期 | 2026-12-15 |
| 状态 | 差距登记与弥补待办（本文档中「现状」均为 2026-12-14 勘查核实事实，附 file:line；状态列「待执行 / 待勘查 / 待确认 / 上游域跟踪」均表示尚未完成；本文档不含真实密钥） |
| 维护人 | zeek.zhao |

## 1 范围

本文档承接 REQ-005 设计文档 v1.1 的拆分规范：登记 **devbox-ts 方案（Tailscale sidecar，归属形态 A）的设计要求与现状之间的差距**，并承载自设计文档 v1.0 §11「工程遗留问题」迁入的全部遗留问题展开与弥补待办。范围边界：

a) 只登记 REQ-005（devbox-ts）归属域内的差距；宿主栈 REQ-004、上游 REQ-003 自身的差距分别登记于其配套 GAP 文档，本文仅在联动处交叉引用；
b) 遗留问题（L1～L8）自 REQ-005 设计文档 v1.0 §11 **全部迁入**本文 §3 展开，设计文档 v1.1 §7 自此仅留一行引用；
c) 编号体系：§2 差距总表用 GAP-01～GAP-10；§3 迁入遗留问题保留原 L1～L8 编号并逐一映射至 GAP 行；弥补路线（§4）对齐 `docs/tasks` 任务册与 `docs/规范/13.4` 批次规划。

## 2 差距总表

状态取值：待执行（动作已明确未实施）/ 待勘查（事实未核）/ 待确认（需求方未拍板）/ 上游域跟踪（归属上游批次）。

| 编号 | 设计要求（REQ-005 条款） | 现状（file:line） | 差距 | 弥补动作 | 归属任务 | 状态 |
|---|---|---|---|---|---|---|
| GAP-01 | 条款 1.3.3：TS 首页卡/短域名/100.x IP 提示**生成函数 owner=solutions/devbox-ts/tools/runtime/**；宿主部署时仅调用；`features.tailscale=false` 只渲染 LAN 卡 | 生成函数本体在上游方案：`solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh:1-27`（IMG-V21-GHP v2.0）、`gen-services-md.sh:1-25`（IMG-V21-GSM v1.0）；调用点 `solutions/devbox-ssh/entrypoint.d/80-services.sh:11,31-40`、`solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:60-66`；本方案 tools/runtime/ 仅 ts-cleanup/ts-extract-hosts 2 件（REQ-005 §2.6） | **渲染函数迁移未发生**：TS 段渲染 owner 未归位本方案，宿主跨方案直调上游内部函数 | 抽出 TS 卡/短域名/IP 提示生成函数入 `solutions/devbox-ts/tools/runtime/`（输入契约冻结：ts-hosts 兼容格式 + `TS_HOSTNAME`/`MAGICDNS_SUFFIX`/`ENABLE_TAILSCALE`/`LAN_IP` 环境面，REQ-005 §3.4.4）；宿主部署/入口脚本改调用位；关闭态只渲染 LAN 卡；随迁补方案内 docs/；执行时扩充 T-19 涉及文件范围并协调 T-12/T-13 热点 | **T-19 域（需求方批示归属）** | 待执行 |
| GAP-02 | 条款 1.3.1 c / 1.3.3 d：ts-lan.bats 归本方案 `tests/`（AGENTS.md §2.2 测试随方案目录）；集成用例标注「需宿主栈在场」；独立 CI 只跑镜像冒烟（REQ-005 §4.1/§4.2） | `ts-lan.bats`（TL1～TL5，SKIP 口径 `:5-6`）唯一实存于 `solutions/devbox-dsh/tests/ts-lan.bats:1-54`；本方案无 `tests/` 目录（REQ-005 §2.6） | 测试文件物理在宿主方案，方案交付物不自含测试 | `git mv` 至 `solutions/devbox-ts/tests/`（保留历史）；保留 SKIP 口径与「不声称通过」约束；同步 AGENTS.md §2.2 测试名册与宿主方案名册 | 本方案域（与 T-18 devbox 系整改协调排期） | 部分完成（git mv 与宿主矩阵名册已由 feat/plan-side TS-04 e5cb647 交付：唯一副本 solutions/devbox-ts/tests/ts-lan.bats、devbox-dsh 矩阵注记同步；AGENTS.md §2.2 名册属仓库根域，登记待 T-18/主代理） |
| GAP-03 | 条款 1.3.2 / §5.2：宿主栈唯一开关 `features.tailscale` → compose 条件声明 → `ENABLE_TAILSCALE` → 渲染开关；`false` 时栈内零残留（REQ-005 §5.4 四断言） | `features` 键全仓 compose/yaml 无命中；宿主栈 compose 无条件内嵌 devbox-ts 服务；部署壳等价链已通：`deploy-state.yaml.example:41` `services.tailscale` → `detect-env.sh:67` `ENABLE_TAILSCALE` → `70-tailscale.sh:14` 判空 | compose 级 features 段缺位：`false` 时栈内仍声明 ts 服务/环境面，零残留语义不可达 | 宿主栈落地开关链（features 段 + compose 条件 + env 注入裁剪）；零残留验收按 REQ-005 §5.4；渲染降级联动 GAP-01 | 宿主栈域（REQ-004 联动；与 T-03/T-04 devbox-stack 移除后编排职责回归协调） | 待执行 |
| GAP-04 | 端口基线单一：`docs/规范/02` §6 终版 **9999**（devbox-dsh） | 三值并存：docs/规范/02 §6「9999」 vs `solutions/devbox-dsh/config/vpn/Caddyfile:209` `:{$WEB_PORT:8000}`、`solutions/devbox-ts/config/ts-serve.json:6` Proxy 8000、`solutions/devbox-dsh/docker-compose.yml` WEB_PORT:-8000、`backup-credentials.sh:75,:105` 硬编码 8080 | 9999/8000/8080 并存，代理面/备份面/文档面不一致 | 统一基线（9999 或 8000 择一，需求方 D 批示裁决），同步 docs/规范/02、compose 默认值、ts-serve.json、备份壳硬编码 | 需求方批示后实施（涉及方案 devbox-dsh/devbox-ts/部署壳） | 待确认（D 批示） |
| GAP-05 | 条款 1.3.2 b：端口发布写在 devbox-ts（写法乙语义），两容器共享 netns 形态全栈一致 | 写法甲 `solutions/devbox-ts/docker-compose.yml:18`（sidecar 挂主容器 `container:`）与写法乙宿主栈（`solutions/devbox-dsh/docker-compose.yml:67` `network_mode: "service:devbox-ts"` + `develop/devbox/local/compose.local.yml:16-18` ports !override）并存 | 双 compose 形态 netns 挂接方向相反，部署语义不唯一 | 本方案自带 compose 样例对齐写法乙，或显式降格声明为「独立部署样例（非宿主编排事实源）」；随 REQ-004 裁决后统一 | 本方案域（与宿主栈 REQ-004 联动裁决） | 部分完成（「独立部署样例（非宿主编排事实源）」降格声明已落 solutions/devbox-ts/docker-compose.yml 头注与 README §2/§7，2026-12-15 feat/plan-side；形态统一仍随 REQ-004 裁决） |
| GAP-06 | 条款 1.3.1 a：Tailscale 组件来源单轨化（上游同步副本 + digest 锁定）；serve 机制单一 | 来源双轨：直装 `1.106.4`（`solutions/devbox-ts/layered/config/layers.yaml:15`；`dockerfiles/Dockerfile.ts:12-22`） vs 副本 `stable-20261208-1604` digest `sha256:72c1e19e...31be4`（`solutions/devbox-ssh/config/mirrors.lock.json:2-8`）；serve 双轨：文件轨 `ts-serve.json`（`ts-entrypoint.sh:38-45`） vs CLI 轨（宿主栈 v20-P1 注记，文件机制 1.104.x 失效） | 镜像内组件与宿主栈实际消费版本可能分叉；serve 配置生效路径二义 | 单轨化：来源统一走同步副本 + mirrors.lock digest 锁定；serve 机制按镜像内实测 tailscale 版本裁决（文件轨若确认失效则删并记录）；裁决前两轨各自有效、不互删 | 本方案域（随下一镜像升版批次执行） | 待执行 |
| GAP-07 | docs/规范/13.4 §8 下沉清单：TS-1/TS-2/TS-4 待确认（门槛例外 docs/规范/13 §4.7）后迁 `common/ts/` | 已落地仅 TS-3（extract-hosts，方案内留薄壳 `ts-extract-hosts.sh:2-5`）；本方案尚无引用 GAP（REQ-005 v1.0 §11-L7） | 上游下沉未完成（非本方案可自决项） | 随 docs/规范/13.4 批次二；本方案作为引用方在册跟踪，不重复实施 | 上游域（docs/规范/13.4 批次二） | 上游域跟踪 |
| GAP-08 | 条款 1.3.1：方案交付物自治含方案内文档族 | `solutions/devbox-ts/` 10 文件无 `docs/` 无 `tests/`（REQ-005 §2.6）；方案文档现集中于仓库根 docs/ | 方案内文档缺失，目录自治度不足 | 随 GAP-01/02 迁移补齐方案内 docs/（编号顺延，遵循 docs/规范/00 与 AGENTS.md §4；与 K-2 外部待确认项核对边界） | 本方案域（随迁移批次） | 部分完成（README.md + config/ts-serve.example.json 已落，2026-12-15 feat/plan-side，README 承载方案内文档职能并注记互引预案；docs/ 编号族独立成族 vs 并入 devbox-ssh 待 K-2 拍板，拍板前不建 docs/） |
| GAP-09 | REQ-005 §6.2：备份链产出完整 TS 信息（sites.tsipv/tsipv4 逐路由、runtime_links.ts_ipv4 端口与实况一致、停机入口指向现行拓扑） | `develop/devbox/local/scripts/backup-credentials.sh:66` 读旧路径 `solutions/devbox-ssh/config/vpn/Caddyfile`（实归 `solutions/devbox-dsh/config/vpn/Caddyfile`）；`:75,:105` ts_ipv4 硬编码 `:8080`（实况 8000）；`stop.sh:13` `BASE_DIR="$REPO_ROOT/solutions/devbox"` 指退役中目录（AGENTS.md §2.1），与现行两容器拓扑组合（`compose.local.yml:5-7`）一致性未核 | 部署壳备份/停机脚本与镜像拆分后实况漂移：sites 段可能缺漏、端口失真、停机/删卷入口可能作用于过期 compose 组合 | 部署壳（develop/devbox/local）修订：Caddyfile 路径改指 devbox-dsh 实况、端口取 `WEB_PORT` env 不硬编码、stop.sh 对齐现行 compose 组合；修订清单在上述三处勘查确认后列明 | 部署壳域（develop/devbox/local；与 T-13 部署壳模板化避让热点） | 待勘查 |
| GAP-10 | REQ-005 §6.3：L3 全删重建后节点身份不可恢复、只能重认证；节点历史与 serve CLI 配置随卷删除丢失 | 身份卷为唯一持久化：`solutions/devbox-ts/docker-compose.yml:29-31`（ts-state）、`solutions/devbox-dsh/docker-compose.yml:36-37,148-149`（tailscale-state）；备份壳只覆盖配置/凭据/缓存（`backup-credentials.sh:44-47,:102`），无卷级备份/导出动作 | TS 身份卷备份能力缺位（是否需要属设计决策） | 需求方拍板是否立项卷级备份/导出（tailscaled state 导出或卷快照，挂 docs/规范/13.1 备份库能力域）；未拍板前以 REQ-005 §6.3 重认证流程为唯一恢复路径 | 需求方拍板（立项与否）→ 部署壳域实施 | 待勘查（立项待确认） |
| GAP-11 | tag 通道矩阵：业务 tag 走 stable/stable-<yyyymmdd>，禁层别名业务引用与镜像缓存混装（docs/规范/20 §4.1-03） | :ts 层别名作业务引用＋无 stable 通道＋镜像与缓存混装（registry:236-243；deploy-state.example TS_IMAGE :ts） | 正式通道缺位，:ts 引用不可控 | 按 docs/规范/10.4 改造清单收敛 stable 通道并解除 :ts 业务引用 | T-07/T-08（CI 改造域） | 待执行 |
| GAP-12 | 红不入库与 CI 产物出口（docs/规范/20 §4.3-03/-05） | PR 构建推内容 tag（零 registry 写违例）＋verify 于 push 后（devbox-ts-build.yml:63-71）＋无 buildx cache＋无 artifact 产物出口（:63-78） | PR 写 registry、先推后测、构建无缓存 | 改造：PR 改 load:true、verify 前置、补 buildx registry cache 与 artifact | T-07（CI 改造域） | 待执行 |
| GAP-13 | 网关代理生成器 gw-render：proxies.yaml → Caddy 站点块渲染（三变体 LAN IP/TS IP/短域名；TS=0 仅 LAN 组）与 gw-reload 钩子（caddy reload） | 阶段三未实施：生成器与 reload 钩子均无实现；契约已落 devbox-gw/deploy/proxies.yaml 六条目模板（v22-GW 契约轮） | 集中代理渲染链缺位，网关镜像无法按路由表出站 | 按决议实施阶段三：gw-render 生成器 + gw-reload 钩子 + kit 镜像挂接（supervisord 托管） | docs/tasks/网关化设计决议-20261215.md（决议 D2/D6 + 实施清单阶段三） | 待执行 |
| GAP-14 | magpie-gw 栈切换：三容器（ts/caddy/应用）→ 两容器（复用 devbox-gw 网关镜像 + magpie 应用容器，决议 D5） | 现役 magpie-gw 仍三容器（magpie-gw-ts/magpie-gw/magpie-gw-caddy）；本轮仅落决议与问卷契约（DEPLOY_ENABLE_TAILSCALE/TS_AUTHKEY/GW_IMAGE） | 双网关并存，栈形态与决议目标态不一致 | 按决议实施 magpie-gw 栈切换（compose/部署壳改造） | docs/tasks/网关化设计决议-20261215.md（决议 D5 + 实施清单阶段三） | 待实施 |
| GAP-15 | dind e2e 扩展：网关三变体渲染端到端验证（LAN IP/TS IP/短域名 × 六条目 feature 门控） | 现有 dind e2e 未覆盖网关集中代理渲染与变体切换 | 变体渲染规则（D6）无自动化回归保障 | dind e2e 增加网关变体用例（随 gw-render 实施批次） | docs/tasks/网关化设计决议-20261215.md（实施清单阶段三） | 待执行 |
| GAP-16 | kit 镜像挂接：devbox-gw 镜像内 supervisord 进程模型（tailscaled〔开关〕+ caddy + gw-render + gw-reload） | 镜像仍为单容器旧进程面；compose.yml.tmpl 骨架已落（单容器 + proxies.yaml ro 挂载 + TS_STATE 卷） | 镜像进程面与决议 D1/D3 目标态不一致 | 镜像批次实施 supervisord 托管三进程 + deploy-kit 挂接 | docs/tasks/网关化设计决议-20261215.md（决议 D1/D3 + 实施清单阶段三） | 待实施（镜像批次） |

## 3 迁入遗留问题展开（原 REQ-005 设计文档 v1.0 §11 L1～L8）

以下 8 项遗留问题自设计文档 v1.0 §11 原样迁入展开，编号沿用；每项标注对应差距行（§2）。

### L1 渲染迁移挂 T-19 域（对应 GAP-01）

TS 首页卡/短域名/IP 提示生成函数现物理位于 `solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh`（IMG-V21-GHP v2.0）与 `gen-services-md.sh`（IMG-V21-GSM v1.0），调用点在 `solutions/devbox-ssh/entrypoint.d/80-services.sh:11,31-40` 与 `solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:60-66`。按 REQ-005 条款 1.3.3（owner=devbox-ts `tools/runtime/`，宿主仅调用，关闭只渲染 LAN 卡）迁移。归属 T-19 域（需求方批示）；docs/tasks 中 T-19 现涉文件范围未列 devbox-ts，执行时须扩充范围并协调 T-12/T-13 热点。状态：待执行。

### L2 tests 归属迁移（对应 GAP-02）

ts-lan.bats（TL1～TL5）现唯一实存于 `solutions/devbox-dsh/tests/ts-lan.bats`（全仓无第二副本，勘查确认）；按 AGENTS.md §2.2「测试随方案目录，无例外」应归 `solutions/devbox-ts/tests/`，其中集成用例（TL2/TL3/TL4 需宿主栈或真机第二台 TS 设备）显式标注，独立 CI 只跑镜像冒烟（TL1 可独立跑）。迁移用 `git mv` 保历史，保留 `:5-6` SKIP 口径与「不声称通过」诚实性约束，同步两方案名册。状态：待执行。

### L3 features.tailscale 开关链（对应 GAP-03）

宿主栈唯一开关（`features.tailscale`）→ compose 条件声明 → `ENABLE_TAILSCALE` → 渲染开关的链路尚未落地：全仓 compose/yaml 勘查 `features` 键无命中，宿主栈 compose 无条件内嵌 devbox-ts 服务；部署壳上游等价链（deploy-state `services.tailscale` → detect-env `ENABLE_TAILSCALE` → 钩子判空）已通。关闭态零残留（REQ-005 §5.4 四断言）为验收标准；联动渲染降级（L1）。状态：待执行。

### L4 端口基线漂移 9999/8000/8080（对应 GAP-04）

`docs/规范/02` §6 终版端口矩阵记 devbox-dsh **9999**；实况 Caddyfile `:{$WEB_PORT:8000}`（`:209`）、ts-serve.json Proxy **8000**（`:6`）、备份壳硬编码 **8080**（`backup-credentials.sh:75,:105`）。三值并存横跨网络文档、镜像代理面、部署壳备份面。统一基线（9999 或 8000 择一）须需求方 D 批示后实施并全链同步。状态：待确认（D 批示）。

### L5 双 compose 形态（对应 GAP-05）

写法甲（本方案自带 compose：sidecar `network_mode: "container:<主容器>"`，主容器持端口发布，`:18`）与写法乙（宿主栈现用：主容器 `network_mode: "service:devbox-ts"`，端口发布写在 devbox-ts 上，`devbox-dsh/docker-compose.yml:67` + `compose.local.yml:16-18` ports !override）并存且挂接方向相反。REQ-005 条款 1.3.2 b 拍板口径为端口发布写在 devbox-ts（写法乙语义）；本方案自带样例对齐或显式降格声明，随 REQ-004 裁决统一。状态：待执行。

### L6 组件来源/serve 机制双轨（对应 GAP-06）

镜像内 Tailscale 直装 1.106.4（`layers.yaml:15`、`Dockerfile.ts:12-22`）与宿主栈消费的上游同步副本 stable-20261208-1604 digest 锁定（`mirrors.lock.json:2-8`）双轨并存；serve 生效路径文件轨（`ts-serve.json`，`ts-entrypoint.sh:38-45`）与宿主栈 CLI 轨（v20-P1 注记：文件机制在 tailscale 1.104.x 已失效，serve 改部署后钩子 CLI 设置、配置持久化 tailscale-state 卷）双轨。裁决前两轨各自有效、不互删；单轨化随下一镜像升版批次。状态：待执行。

### L7 common/ts 下沉未完（对应 GAP-07）

docs/规范/13.4 §8 下沉清单：TS-1/TS-2/TS-4 待确认（依赖 docs/规范/13 §4.7 门槛例外），TS-3（extract-hosts）已落地（方案内留薄壳 `solutions/devbox-ts/tools/runtime/ts-extract-hosts.sh:2-5`，本体 `common/ts/extract-hosts.sh`）。本方案作为引用方在册跟踪，不重复实施，随 docs/规范/13.4 批次二推进。状态：上游域跟踪。

### L8 方案文档族缺失（对应 GAP-08）

`solutions/devbox-ts/` 实存 10 文件（config/layered/scripts/tools/dockerfiles/compose 等），无 `docs/` 无 `tests/` 目录（勘查实证）；方案内文档族缺失，交付物自治度不足。随 GAP-01/GAP-02 迁移批次补齐（编号顺延，遵循 docs/规范/00 与 AGENTS.md §4 文档规范；与 README §6 K-2「devbox-ts 文档归并」外部待确认项核对边界，避免重复归并）。状态：待执行。

## 4 弥补路线（对齐 docs/tasks 与 docs/规范/13.4）

| 批次 | GAP 行 | 归属 | 对齐对象 |
|---|---|---|---|
| 批次一（本方案域迁移，随 T-19/T-18 排期） | GAP-01（渲染函数迁入 `tools/runtime/` + 宿主调用位改接 + LAN-only 降级）、GAP-02（ts-lan.bats git mv）、GAP-08（方案内 docs/ 补齐，与 GAP-01/02 同批） | devbox-ts 方案 + 宿主调用位改接 | `docs/tasks` T-19 域（涉文件范围须扩充登记 devbox-ts）与 T-18（devbox 系整改）协调排期；热点避让 T-12/T-13 |
| 批次二（宿主栈/部署壳联动） | GAP-03（features.tailscale 开关链 + 零残留验收）、GAP-05（compose 形态统一）、GAP-09（备份壳路径/端口/stop.sh 修订） | 宿主栈 REQ-004 + 部署壳 develop/devbox/local | REQ-004 配套 GAP 文档；T-03/T-04（devbox-stack 移除后编排职责回归）；T-13（部署壳模板化）热点避让 |
| 批次三（需求方批示后） | GAP-04（端口基线统一 9999/8000/8080）、GAP-10（TS 身份卷备份立项与否） | 需求方 D 批示 → 跨方案实施 | `docs/规范/02` §6 端口矩阵、`docs/规范/13.1` 备份库能力域（bk_* 若立项卷级备份） |
| 批次四（上游域，非本方案自决） | GAP-06（来源/serve 单轨化，随镜像升版）、GAP-07（common/ts 下沉 TS-1/2/4） | 镜像升版批次 + docs/规范/13.4 批次二 | `docs/规范/13.4` §8 下沉清单与批次规划；`docs/规范/01` 镜像登记册联动 |

依赖与约束：

a) GAP-01 是 GAP-03 关闭态渲染降级的前置（无迁入函数则降级无实现载体），批次一先行；
b) GAP-09 的备份壳修订涉及部署壳热点（T-13 模板化改造区），执行前须与 T-13 协调避免双写；
c) GAP-04 裁决结果回写 `docs/规范/02` §6 与本表状态列；GAP-10 拍板结果回写本表并同步 REQ-005 §6.4；
d) 全部动作不 commit、留工作区由主智能体收口；各 GAP 完成后在其行内更新状态并升版本文档（本文档 SemVer 语义：结构不兼容升主版本）。

## 5 修订历史

| 版本 | 日期 | 修订人 | 修订说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：随 REQ-005 设计文档 v1.1 拆分新建；§2 差距总表 GAP-01～GAP-10（含渲染函数迁移 GAP-01 必入项与备份链勘查新增 GAP-09/GAP-10）；§3 承接设计文档 v1.0 §11 遗留问题 L1～L8 全部迁入展开并逐项映射 GAP 行；§4 弥补路线四批次对齐 docs/tasks（T-18/T-19 等）与 docs/规范/13.4 下沉批次 |
| v1.1 | 2026-12-14 | zeek.zhao | 规范符合性判定新增：GAP-11（tag 通道矩阵未落地/:ts 业务引用）、GAP-12（PR 写 registry＋先推后测＋无 buildx cache/artifact），总表 10→12 项；随 docs/需求/REQ-005-devbox-ts-设计文档.md v1.2「7 规范符合性」章产出 |
| v1.2 | 2026-12-15 | zeek.zhao | 状态列回填（feat/plan-side W1-SIDE 链）：GAP-02 部分完成（git mv/宿主名册随 TS-04 e5cb647；AGENTS.md §2.2 同步待 T-18 域）、GAP-05 部分完成（compose 降格声明已落，统一待 REQ-004）、GAP-08 部分完成（README+example 已落，docs/ 族待 K-2）；本链未实施 GAP-01（T-19 域）并如实登记。注：本链按任务书「每任务一 commit」执行，与 §4 d)「不 commit 留工作区」条款冲突处已登记于 docs/tasks/执行记录-W1-SIDE.md，由主代理收口 |
| v1.3 | 2026-12-15 | zeek.zhao | v22-GW 契约轮（feat/v22-gw-contract）：文件名随全链改名同步 git mv（devbox-ts→devbox-gw，注记留痕）；§2 总表 12→16 项新增网关化差距 GAP-13～GAP-16（gw-render/gw-reload 生成器、magpie-gw 栈切换、dind e2e 扩展、kit 镜像挂接），全部引用 docs/tasks/网关化设计决议-20261215.md；既有 GAP-01～GAP-12 行保持原状 |
