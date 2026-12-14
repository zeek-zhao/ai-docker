# 执行记录 — W1-BK（实施子代理 w1-bk）

分支 `feat/plan-bk`（worktree ai-docker-main-wt-bk）。链任务：BK-05 → BK-03 → KEY-02，每任务一 commit（三件套：实现+文档+本记录）。common/ 只读；真实备份仓零接触（远端操作一律 mock/干跑）；真实密钥零出现。

---

## BK-05 单仓迁移改造（2026-12-15）

**拍板口径**：统一 `<owner>/backup` 单仓 + `<子域>/<主机名>/<时间戳>` 隔离（推翻独立 path 仓）；common/backup-lib.sh 为唯一实现正源，方案侧只允许薄壳/候选链引用，删除本地重复实现。

### 勘查（grep -rn backup solutions/ 排除 common）

| 方案 | 分叉副本 | 消费点 |
|---|---|---|
| devbox-ssh | `lib/backup-lib.sh`（git 通道 v21-M6 旧版）+ `lib/config-lib.sh`（缺 v20-P4.2k sed 降级） | tools/v21/config-push:13、tools/v21/config-fetch:14-15 |
| mcp-gw | `tools/lib/backup-lib.sh`（api 通道旧版）+ `tools/lib/config-lib.sh`（差 65 行） | tools/fetch-config.sh:12、tools/make-backup.sh:11、tools/fetch-legacy.sh:12、tests/config-gov.bats:84 |
| mcp-suite | tools/backup-config.sh + tools/fetch-config.sh（内联 GitHub Contents API PUT/GET 直写，非 lib 分叉而是第二实现） | deploy-up.sh（宿主侧） |
| magpie-gw | 无分叉（W0 已收敛 common 正源）；但引用了已更名的旧函数（见巡检修复） | tools/make-backup.sh、tools/fetch-config.sh |

config-lib 两份本地副本均无外部消费方（grep tools/entrypoint.sh/.d/tests/scripts/deploy/layered 零命中），随 BK-05 一并删除（docs/13.1 §8 副本-1/副本-2 收敛口径）。

### 改动

1. **devbox-ssh**：`lib/backup-lib.sh` 重写为薄壳（候选链 `仓库根 common → /kit/common`，source 成功 return/exit，找不到 FATAL rc1；保留 config-fetch 的 readlink 回退兼容）；`lib/config-lib.sh` 删除。消费方 tools/v21/config-push、config-fetch 无需改动（仍 source lib/ 薄壳）。
2. **mcp-gw**：删 `tools/lib/` 两副本（目录移除）；4 个消费点改三级候选链（方案局部 common → 仓库根 common → /kit/common），头部依赖注释同步。
3. **mcp-suite**：backup-config.sh、fetch-config.sh 重写为薄壳，保持 CLI 契约（[yaml] 位置参数 / --host / --file）、validate 推送门禁、RSZ- 命名防双前缀、.mcp-suite.local 凭证/仓源（GH_TOKEN_FILE→BK_TOKEN_FILE）；推送改 `bk_push_file`（blob→tree→commit→ref 契约，docs/13.1 §6.3.1），拉取改 `bk_list_dir/bk_pick_latest/bk_download_file`；新增 `DRY_RUN=1` 干跑（打印将执行动作不触网）。
4. **magpie-gw**：无分叉可删；巡检修复见下。

### 巡检修复（方案侧消费点缺陷，非 common 缺陷）

- **W0-5 更名遗留**：common 已将 token 函数更名 `bk_token()`，方案侧仍引用旧名 `bk_token_resolve` 共 7 处（magpie-gw make-backup/fetch-config、mcp-gw 三脚本、mcp-suite 两脚本）→ 全部改 `bk_token`。修复前 magpie/mcp-gw 运行期必挂（函数不存在→token 空→FATAL）。
- **magpie-gw make-backup cred() 嵌套回落**：`v()` 文本 grep 只认扁平键 `credentials.<name>:`，而唯一源真实格式为嵌套 `credentials:` 块（deploy-up 渲染与 deploy-state fixture 同形）→ cred() 增加嵌套块 awk 回落。修复前对嵌套唯一源必误报「缺 web_key」。
- **backup.bats 环境隔离**：setup 改 export MAGPIE_GEN_DIR 指向临时目录；test 6 断言指向 `$LOCALDIR/gen/help.html`（gen-help 实际落盘名），不再写仓库工作树。

### 登记项（不修/待执行）

- **登记（域外不修）**：magpie-gw tools/gen-help.sh:142 chmod 硬编码 `/work/generated/help.html`，与 47 行动态 GEN_DIR 不一致（MAGPIE_GEN_DIR 未设时 chmod 目标≠实际落盘，且 /work 归 root 必挂）；头注释写 index.html、实现落盘 help.html。归 magpie-gw help 页域。
- **待执行（镜像接线，归镜像/CI 域）**：devbox-ssh-build.yml 构建上下文=solutions/devbox-ssh 无 common/，薄壳在重建镜像内备份操作将显式 FATAL（需 Dockerfile.app COPY common/ 或上下文接线 /kit/common）；mcp-gw build 同理（entrypoint 首启 fetch 回退）。现网已建容器不受影响。docs/13.1 §8 副本-1/副本-2 状态翻转待 docs 域回写。

### 断言（验收）

- **grep 断言（方案侧无第二套备份实现）**：`api.github.com` 于 solutions 仅剩非备份子系统（08-source-policy 探针、devbox-dsh 发版查询/gist、新增负向断言用例自身）；`X PUT`/`git/trees`/blob 直写零残留；`tools/lib` 引用零残留。
- **bats（全绿）**：magpie-gw tests/backup.bats **6/6**；mcp-gw tests/config-gov.bats **12/12**（含新增 BK-05 收敛断言）；mcp-suite tests/config-gov.bats **7/7**（含新增薄壳+DRY_RUN 断言）；devbox-ssh tests/backup-lib.bats **2/2**（宿主侧；镜像内无 common 自动 skip）。
- **干跑**：mcp-suite `DRY_RUN=1 backup-config.sh <fixture>` 输出 `将推送 …/main:mcp/RSZ-ci-runner-<stamp>.yaml …未触远端`；`DRY_RUN=1 fetch-config.sh` 输出拉取计划；devbox-ssh 薄壳 source 后 `bk_keep`=5、bk_* 七函数+快照函数全在；config-fetch 加载链绿（仅因缺参正常退出）。

### 删除清单

`solutions/devbox-ssh/lib/config-lib.sh`、`solutions/mcp-gw/tools/lib/backup-lib.sh`、`solutions/mcp-gw/tools/lib/config-lib.sh`（`lib/backup-lib.sh` 与 `mcp-suite/tools/{backup,fetch}-config.sh` 为重写非删除；git 记 D3 删 + M 重写）。

---

## BK-03 保留策略落地（2026-12-15）

**口径**：`BK_KEEP=5` 默认滚动保留 + 同子域双主机名不互覆（common/backup-lib.sh `bk_keep/bk_snapshot_push/bk_snapshot_prune` 已实现，本任务只做调用点核对、功能断言与文档统一）。

### 调用点传参核对

方案侧 tools/ 运行时域 grep `BK_KEEP`：devbox-ssh / mcp-gw / mcp-suite / magpie-gw **零覆写**——全部调用点走正源默认 5，无需改传参。语义边界：BK_KEEP 仅作用于目录型快照（`bk_snapshot_*`，布局 `<子域>/<主机名>/<时间戳>`）；单文件快照链 mcp/RSZ-* 为全量历史，口径见 docs/02 §7.2 第 6 条。

### 功能断言（mcp-gw tests/config-gov.bats 新增，宿主侧直驱 common 正源）

- `HOSTNAME=h1/h2 bk_snapshot_push gw …` → `$BK_SNAPSHOT_DIR/gw/` 下 h1、h2 两目录互不覆盖、各含自家文件；
- h1 造 7 份时间戳目录（20260101-000001…7）→ `bk_snapshot_prune gw h1` → 剩 **5**；
- `BK_KEEP=2 bk_snapshot_prune gw h1` → 剩 **2**（env 覆写生效）。

### 文档口径统一（保留 5 份）

- solutions/mcp-gw/README.md:17（备份快照通道注释）
- solutions/devbox-ssh/docs/00-v21方案书.md:17（D3-修订行）
- solutions/mcp-suite/docs/02-部署运维.md:87-89（§7.2 第 4/5 步薄壳化描述 + 新增第 6 条保留口径）
- 本记录（调用点核对结论）

### 断言（验收）

- bats：mcp-gw **14/14**（BK-03 功能断言 + 调用点无覆写断言在内）、mcp-suite **8/8**、devbox-ssh **3/3**、magpie-gw 6/6（本任务未动）；
- 文档 grep：`BK_KEEP … 5 份` 于上述三处命中，保留数口径一致；
- 遗留：保留数巡检项归 KEY-02 patrol 工具（下节）。

---

## KEY-02 凭证轮换巡检提醒（2026-12-15）

**落点**：仓内无 weekly patrol workflow（.github/workflows 仅 build/local-ci/mirror-sync），按任务二选一走方案 tools/ops：新增 `solutions/devbox-ssh/tools/ops/credential-patrol.sh`（只读，不自动轮换，零网络调用可离线）。

### 三档制周期口径（docs/19 表常量注明）

脚本头 + 输出头注明：轮换周期三档制 docs/19-Key统一管理规范.md §8.2（2026-12-14 拍板）——档① SSH/密码类 90d、档② API key 类（GH/TS）180d、档③ 会话类随登出（NOFIXED）；三档未单列维持 180d。DUE_SOON 阈值 30d（DUE_SOON_DAYS 常量）。

### 输入与分档

读 make-credential 同构 yaml（`credentials.<名>` 嵌套块）meta 键：`rotate_interval_days`（最高优先）→ `tier: 1|2|3` → 名称启发式（*authkey*/*session*/*dsh*→③；*ssh*/*password*/*web_key*/*secret*/*root*→①；含 token/api/pat/key→②；兜底②）。缺 `last_rotated` → UNKNOWN 缺登记（列入提醒，巡检即补登记入口）。

### 输出格式（可断言）

`OVERDUE|名|周期Nd|上次轮换<date>|应轮换<date>|已超期Nd` / `DUE_SOON|…|剩Nd` / `OK|…|剩Nd` / `UNKNOWN|名|缺登记(...)` / `NOFIXED|名|三档制③会话类/revoke-制: 随登出轮换, 不设固定周期`；末行 `汇总: OVERDUE=n DUE_SOON=n OK=n UNKNOWN=n NOFIXED=n`。仅输出 meta 与状态，绝不输出凭证值。

### 断言（验收：假日期数据离线跑通）

tests/credential-patrol.bats + fixtures/credential-patrol-fixture.yaml（7 项假数据，--date 2026-12-15）：
- **2/2 绿**：五态格式断言（OVERDUE=2 DUE_SOON=1 OK=2 UNKNOWN=1 NOFIXED=1 全行级精确匹配）+ 零凭证值/零网络/幂等断言；
- 回归：devbox backup-lib.bats 3/3 + patrol 2/2 = 5 ok 0 fail；
- 过程教训：awk 输出行分隔初版用 TAB 被 `read` 按 IFS 空白塌缩（双 TAB 连写字段错位）→ 改 `\037` 单元分隔符。

### 遗留

- weekly patrol workflow / 定时接线不在本任务文件域，工具已就绪（`.github/workflows` 未来 patrol job 直接 `bash tools/ops/credential-patrol.sh --file <凭证yaml>`）；
- 方案侧凭证 yaml 现均无 `last_rotated/rotate_interval_days` meta——首次实跑将全量 UNKNOWN，即「补登记」提醒的预期效果；
- common/backup-lib.sh 镜像接线（devbox-dsh kit COPY common/）为 W0/接线任务遗留（BK-05 记录已注明）。


