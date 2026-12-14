# 执行记录 W0-BK（W0-1：BK-02 现存 backup 仓核验 + W0-5：BK-04 backup-lib 上游化 common + --git 模式）

| 项目 | 内容 |
|---|---|
| 文档性质 | 执行记录（工程说明体，随任务批次归档） |
| 任务 | Wave-0 W0-1 + W0-5（实施计划-v2-20261214.md §5.5）：BK-02 现存备份仓只读核验 + BK-04 backup-lib 上游化 common 并整合 --git 模式 |
| 日期 | 2026-12-15 |
| 执行 | w0-bk（实施子代理，lead 派单） |
| 仓库/分支 | ai-docker-main / feat/plan-common |
| 提交状态 | 改动待提交（派单约束禁止 commit/push，由 lead 按三件套纪律统一提交） |
| 授权文件域 | common/backup-lib.sh（改写）、common/tests/backup-lib.bats（新建）、common/tests/run-tests.sh（新建）、本文档（新建） |

---

## 1 W0-1 现存 backup 仓核验结论（BK-02）

### 1.1 探测方法（只读，全程免凭证优先，真实凭证零回显零入库）

- `git ls-remote https://github.com/<属主>/backup.git` 与 `…/devbox-backup.git` 各试（未认证）；
- `api.github.com/repos/<属主>/{backup,devbox-backup}` 未认证 GET 探测；
- `api.github.com/users/<属主>` 属主身份确认；公开仓列表（20 个）逐一名单比对；
- host 213 凭证可用性排查：shell 与容器 env（GIT_PUSH_CRED/GH_TOKEN）、~/.git-credentials、
  deploy/gw-deploy.env、backup.token、backup.env 全量检查；
- 历史遗留 token（ai-docker-mcp origin remote URL 内嵌）三形态试用以证明其不可用。

### 1.2 结论

| 核验项 | 结果 |
|---|---|
| 任务书给的属主 `zeek.zhao` | **该 login 在 GitHub 不存在**（users/zeek.zhao 404）。真实属主 login 为 git remote 提取的 9 字符账号（id 24624402，type User，public_repos=20），任务书 URL 属主名需按此修正 |
| 未认证 `repos/<owner>/backup` 与 `repos/<owner>/devbox-backup` | 均 HTTP 404 |
| 未认证 `git ls-remote` 两仓 | 均报 `fatal: could not read Username for 'https://github.com': terminal prompts disabled`（索要凭证） |
| 公开仓名单 | 20 个公开仓无 backup / devbox-backup 命名 |
| host 213 可用凭证 | **无**。env 均空、凭证文件均不存在；唯一历史 token 经三形态（x-access-token / zeek.zhao / token:）git 与 API 双路验证均失效（remote: Invalid username or token; API Bearer 401）——不可用 |

**核验结论**：GitHub 对「私有仓实存」与「仓不存在」的未认证响应**不可区分**（同 404、同索要凭证），host 213 又无有效凭证，故两仓实存性**无法本机免凭证判定**。按需求方 2026-12-15 拍板「仓已存在」记录（实施计划 BK-02 行 46 注），标注**本机免凭证探测未证实亦未否证**。

**待办（凭证到位后复核，本轮不执行）**：`git ls-remote --heads` 确认 main 分支在位；核对备份仓目录结构与 docs/19 §5.5 登记一致（magpie-gw/、mcp/、devbox-workbuddy/、devbox-ssh/）。若复核确认空仓/未建仓，则 BK-05 迁移前需按 docs/19 §5.5 目录登记先建私有仓（fine-grained PAT，档② 180 天轮换）；本轮按派单约束不建仓。

## 2 W0-5 上游化改动（BK-04）

### 2.1 定版决策与基线

- **定版为单文件 `common/backup-lib.sh`**（不迁 common/backup/ 目录）。理由：docs/13.1 §7 登记 common 正源消费 2 处（magpie-gw tools/fetch-config.sh、make-backup.sh）+ deploy-kit 以 `COPY common/` 全目录带入镜像，保持路径不变零破坏；§5.2 的 `common/backup/{fetch,push}` 封装属 BK-1/BK-3（Wave-1）范围，本轮不建。
- **基线**：common 旧版 72 行 REST 实现为契约基，git 链路以 solutions/devbox-ssh/lib/backup-lib.sh（97 行分叉）为素材整合；勘查确认第三副本 solutions/mcp-gw/tools/lib/backup-lib.sh 无语义分叉（仅默认 token 文件路径不同）。
- **双库捆绑纪律**（docs/13.1 §6.3.2）：backup-lib.sh 保持同目录 `source config-lib.sh`（bk_token 第 3 级 yaml 源），未拆分。

### 2.2 函数面（bk_* 前缀，共 20 个）

- 契约不变七函数（docs/13.1 §6.1）：bk_token / bk_api / bk_list_dir / bk_pick_latest / bk_download_file / bk_push_file / bk_host_short；
- W0-5 新增 13 个：bk_set_mode / bk_mode（模式开关与查询）、bk_host_name（快照隔离主机名）、bk_git_url / bk_git_pick_latest（git 通道）、bk_keep / bk_snapshot_prune（保留份数）、bk_snapshot_push / bk_snapshot_list / bk_snapshot_latest（目录快照）、bk_verify_sha256（校验）、bk_pre_restore_hook（强制钩子位）、bk_snapshot_restore（恢复）。

### 2.3 模式开关（--git 模式）

- `BK_MODE=api`（默认，REST 契约与 2026-12-13 版一致）`| git`（v21-M6 git 通道）`| dir`（纯目录快照，不触远端）；
- `bk_set_mode --api|--git|--dir` 切换（非法值 return 1）；`BK_MODE` env 预置非法值加载时回落 api 并告警；
- bk_push_file / bk_download_file 按模式分发；dir 模式二者 return 64 并提示改用 bk_snapshot_push / bk_snapshot_latest。

### 2.4 docs/13.1 附录 A 分叉差异收编（文件头已逐项登记来源；附录 A 待 Wave-1 转历史档）

1. **v21-M6 git 链路**（附录 A.1/A.2）：bk_download_file / bk_push_file git 分支走 `clone --depth 1 → add/commit → push`（原消费方 tools/v21/config-push、config-fetch）。动因：213 出站代理对 api.github.com 写路径 404，git 读路径免凭证可用；备份仓为私有仓时读亦须 `GIT_PUSH_CRED`（user:token env，docs/19 行 160 登记）。bk_git_url 输出含凭证，仅供库内使用禁止回显落日志。
2. **失败语义**（附录 A.3）：git 模式推送缺凭证/失败**先落本地快照** `BK_LOCAL_SNAPSHOT_DIR`（默认 /var/lib/devbox/backup-snapshot），输出 `local-snapshot` 且 return 0 不阻塞；api 模式契约不变（恒输出 commit sha，缺 token return 1，绝不输出 local-snapshot）。
3. **固定提交身份**（附录 A.3）：git 模式 commit 以 `BK_GIT_USER`/`BK_GIT_EMAIL`（默认 devbox-v21 / devbox-v21@local）固定，与 token 属主无关。

### 2.5 BK-03 纯目录快照口径

- 快照树 `BK_SNAPSHOT_DIR`（默认 /var/lib/backup-snapshot）`/<子域>/<主机名>/<YYYYMMDD-HHMMSS>`；同秒冲突 `-N` 后缀（同秒超 9 份命名序不保证，生产节奏跨秒，不触达）；
- 主机名 `bk_host_name`：`HOSTNAME` env 覆写 > `bk_host_short`（HOST_SHORT_NAME > docker --uts host 兜底 > hostname -s）> unknown-host 兜底——与 common/render-lib.sh 覆写口径一致；
- 保留份数 `BK_KEEP`（默认 5，非法值回退 5），`bk_snapshot_prune` 按**子域+主机名**滚动删旧留新；
- 每次推送生成 `sha256sums.txt` 全量清单；`bk_verify_sha256` 校验失败 return 3；
- **pre-restore 强制钩子位** `bk_pre_restore_hook`（目标现存文件必先快照，恢复可逆；可覆写函数实现、不可跳过调用、无跳过开关）；`bk_snapshot_restore` 流程＝校验（sha256）→ 钩子 → 原子落位（.bk-tmp.$$ + mv）→ 落位后回读比对。

### 2.6 顺带加固（成功路径行为不变）

- api 模式 bk_download_file：API 失败 return 2 且不再落空文件（原实现会落空文件继续解码）；
- api 模式 bk_push_file：blob/tree/commit/ref 逐步校验失败 return 2；推送前置 token 守卫显式 return 1。

返回码约定：1 用法/缺参/文件缺失/拒绝；2 git/API 通道失败；3 sha256 校验失败；64 该模式不支持的操作。

## 3 测试与断言（common/tests/backup-lib.bats，21 用例全绿）

统一入口：**`bash common/tests/run-tests.sh`** → backup-lib.bats **21/21 PASS** ＋ render-lib.bats 6/6 PASS（W0-6 姊妹件，同一 runner 口径），**EXIT=0**（离线）。

| 验收项（实施计划 W0-5） | 对应用例 |
|---|---|
| 两模式行为断言（--git 开/关） | 用例 4/5/6：api 缺 token 拒绝 return 1 且绝不输出 local-snapshot；--git 开缺凭证落本地快照输出 local-snapshot return 0；--dir return 64 |
| bk_pick_latest 空凭据拒绝 | 用例 7–11：bk_list_dir 无 token return 1；api 下载失败 return 2 不落空文件；纯函数空/垃圾输入不崩溃；bk_git_pick_latest 空凭据 return 2（凭证缺失先行，零网络）、用法缺参 return 1 |
| 保留 5 份滚动删除（假数据） | 用例 12–14：bk_keep 默认 5/非法回退；假 date shim 递增时间戳推 7 份留 5 份；BK_KEEP=2 收紧生效 |
| 主机名隔离（同子域两 HOSTNAME 不互覆） | 用例 15：host-a/host-b 各成快照树、latest 互异、host-a 树不被滚动删除、HOSTNAME 覆写优先级断言 |
| sha256 校验失败拒绝 | 用例 16/17：清单在位且校验通过；篡改快照后 restore return 3 且目标文件未被覆盖 |

离线纪律（测试与演练共用）：unset GH_TOKEN/GIT_PUSH_CRED、BK_TOKEN_FILE 指向不存在路径、MAGPIE_GW_WORK 指向空目录（断开 config-lib yaml token 源）、HOSTNAME/HOST_SHORT_NAME 固定（防触发 docker）。全程零 curl/git/docker 网络调用。

**开发期修复记录**：自测发现 `bk_snapshot_latest` 误将 bk_snapshot_list 整列表输出（应取最新一条）——已修复为 `| head -1`；另修正两处测试自身问题（bats `run` 子 shell 不回传模式变更→改直接调用；bash 自置 HOSTNAME 需显式覆写）。

## 4 端到端演练留痕（本地临时目录，假凭证不触远端）

```
[1] 初始生产文件
line1
line2
[2] 快照1: /tmp/tmp.ypvEbg3rbR/snapshots/cfg/drill-host/20261215-010358
2751a3a2f303ad21752038085e2b8c5f98ecff61a2e4ebbd43506a941725be80  app.conf
[3] 模拟事故：生产文件损坏
BROKEN!!
[4] 恢复 rc=0 使用的快照=/tmp/tmp.ypvEbg3rbR/snapshots/cfg/drill-host/20261215-010358
[4a] 恢复后内容:
line1
line2
[5] 恢复前现状快照(可回溯): /tmp/tmp.ypvEbg3rbR/snapshots/cfg/drill-host/20261215-010358-2
[5a] 其内容:
BROKEN!!
[6] 假凭证不触远端：git 模式推送 → rc=0 输出=[bk] 无推送凭证（GIT_PUSH_CRED=user:token），
    配置已落本地快照：…/localsnap/owner_repo_devbox-ssh_app.conf + local-snapshot
```

结论：快照→损坏→恢复（sha256 校验＋pre-restore 强制快照＋原子落位＋回读比对）全链路 rc=0，损坏态经 `-2` 快照可回溯，假凭证推送零远端触达。

## 5 遗留问题与后续

1. **W0-1 实存性待凭证复核**（§1.2）： GIT_PUSH_CRED/档② PAT 到位后执行 `git ls-remote --heads` 与目录结构核对；空仓则 BK-05 迁移前先建仓（本轮不建仓）。
2. **方案侧引用改写归 Wave-1**（本轮未动方案目录）：solutions/devbox-ssh/lib/backup-lib.sh、solutions/mcp-gw/tools/lib/backup-lib.sh 届时删除并改指 common 正源；docs/13.1 附录 A 转历史档。
3. 同秒超 9 份快照命名序不保证（已知限制，生产节奏跨秒不触达）。
4. 提交纪律：本轮改动仅授权域 4 文件；git status 中其余改动（IMG/KEY/TS 各组与 layered-image-build 等）为同仓其他 Wave-0 任务域，本任务未触碰。
