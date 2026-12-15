# 执行记录-W1-SIDE（实施计划-v2 · W1-SIDE 链）

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

> **任务来源**：`docs/tasks/实施计划-v2-20261214.md` §Wave-TS/Wave-KEY/域 B——TS-04（devbox-ts 接入 common/ts）、KEY-03（TS 凭证注入对齐）、DOM-02（T-18 域 B GAP 实施）。
> **执行者**：w1-side（实施子代理）；**分支**：`feat/plan-side`（基线 HEAD `ebb60b9`，git worktree `ai-docker-main-wt-side`）。
> **记录时间**：2026-12-15T01:46:00+08:00。
> **约束遵守**：未执行 git push；改动仅触及授权域（`solutions/devbox-ts/**`、`solutions/devbox-dsh/tests/**`、本记录）；`common/` 只读引用未改主文件；真实密钥零出现（测试全部 env 覆写，垫片值均为非真实占位串）。
> **环境事实**：bash 5.1.16 / bats 1.2.1 / jq / curl（/usr/bin）；宿主已装真实 tailscale（/usr/bin/tailscale，测试靠 `tests/bin/` 同名垫片遮蔽）；hadolint 未安装（Dockerfile 语法校验以 `bash -n` 入口/构建脚本全量 + 内容静态断言为准，**待执行**标注见各任务遗留）。

---

## 1. TS-04 devbox-ts 接入 common/ts

### 1.1 拍板依据

依据 `docs/tasks/实施计划-v2-20261214.md` Wave-TS TS-04 拍板：**构建期把 `common/ts/` COPY 进 devbox-ts 镜像（`/opt/devbox/common/ts`）+ 运行期 PATH 注入；入口/工具调用点改用镜像内副本**；`ts-lan.bats` 随本任务迁入 `solutions/devbox-ts/tests/`（GAP-02，T-18 域 B G-06 同步落地）。

### 1.2 改动清单

| 文件 | 性质 | 说明 |
| --- | --- | --- |
| `solutions/devbox-ts/layered/config/layers.yaml` | 改 | copy_entries 移除仓库薄壳 `tools/runtime/ts-extract-hosts.sh`（镜像内必失效路径），新增 `context/common-ts/`（context 语义：真实 COPY 进镜像且参与内容寻址 hash）；附 TS-04 拍板注记 |
| `solutions/devbox-ts/scripts/build.sh` | 改 | CA 注入后新增 staging：`rm -rf layered/context/common-ts && cp -a "$REPO_ROOT/common/ts/." layered/context/common-ts/`（先清后拷，保证内容寻址真实） |
| `solutions/devbox-ts/dockerfiles/Dockerfile.ts` | 改 | 新增 `COPY context/common-ts/ /opt/devbox/common/ts/` + `chmod 755`（覆盖 `*.sh` 与 `ts-cli`）+ 符号链接 `/usr/local/share/devbox/tools/runtime/ts-extract-hosts.sh → /opt/devbox/common/ts/extract-hosts.sh` + `ENV PATH="/opt/devbox/common/ts:${PATH}"`；原仓库薄壳 COPY 行删除 |
| `solutions/devbox-ts/tools/runtime/ts-extract-hosts.sh` | 改写 | 镜像副本优先（`/opt/devbox/common/ts/extract-hosts.sh` 存在即 exec 之）；仓外回退仓内相对路径；仅路径转发零解析逻辑（解析唯一实现在 `common/ts/extract-hosts.sh`） |
| `solutions/devbox-ts/dockerfiles/ts-entrypoint.sh` | 改 | 工具调用点注记（镜像内 `/opt/devbox/common/ts`）；`ts-cleanup.sh` 调用点改为镜像内副本路径 `/usr/local/share/devbox/tools/runtime/ts-cleanup.sh`；新增测试缝 env：`TS_UP_RETRY_SLEEP`（默认 10，原语义不变）、`TS_SERVE_DELAY`（默认 3，原 sleep 3 语义不变），附 env 文档行 |
| `solutions/devbox-ts/tests/run-tests.sh` | 新建 | 测试入口（G-06）：注入 `TS_SOL_ROOT`，PATH 前置 `tests/bin`+`tools/runtime`，凭证卫生 unset（`TS_AUTHKEY`/`TAILSCALE_API_KEY`/`TS_API_KEY`/`TS_API_KEY_FILE`/`TS_API_ENDPOINT`），`bats --tap` 三文件 + 离线汇总 |
| `solutions/devbox-ts/tests/ts-common.bats` | 新建 | TS-04 静态/结构性断言 9 用例（详见 1.3） |
| `solutions/devbox-ts/tests/ts-entry.bats` | 新建 | 入口离线端到端 4 用例（mock tailscale/tailscaled 垫片） |
| `solutions/devbox-ts/tests/bin/tailscale` `tailscaled` | 新建 | 离线垫片：记录调用日志；`up` 支持计数文件编排失败次数（`MOCK_TS_UP_FAILS_FILE`）；按参数扫描定位子命令（兼容 `tailscale --socket=<path> up ...` 旗标先行形态） |
| `solutions/devbox-dsh/tests/ts-lan.bats` → `solutions/devbox-ts/tests/ts-lan.bats` | git mv | GAP-02 归属迁移（TL1–TL7 用例内容未变，仅头部加归属注记） |
| `solutions/devbox-dsh/tests/run-tests.sh` | 改 | 默认容器矩阵移除 `ts-lan.bats`（现行默认 9 文件），附迁移注释 |
| `solutions/devbox-dsh/tests/MATRIX.md` | 改 | 「测试用例复用说明」追加迁移注记（历史 13 文件/147 用例清点数字不回溯改写） |
| `solutions/devbox-ts/layered/.gitignore` | 新建 | `state/`、`context/common-ts/`、`context/ca/` 出库（构建产物不入库） |

### 1.3 断言命令与输出摘录

**① 构建语法校验**（hadolint 缺失，以 `bash -n` 全量替代）：

```
$ bash -n scripts/build.sh dockerfiles/ts-entrypoint.sh tools/runtime/ts-extract-hosts.sh \
    tools/runtime/ts-cleanup.sh tests/run-tests.sh tests/bin/tailscale tests/bin/tailscaled
bash -n ALL OK
```

**② bats 全绿**（`./tests/run-tests.sh`，20/20 pass / 0 fail）：

```
ok 1 001 构建期 COPY：common/ts 进镜像 /opt/devbox/common/ts（TS-04 拍板）
ok 2 002 运行期 PATH 注入 /opt/devbox/common/ts（镜像内按名可调用 ts-cli）
ok 3 003 镜像内 ts-extract-hosts.sh 为符号链接→镜像内副本（非仓库薄壳）
ok 4 004 镜像不再 COPY 仓库薄壳文件（仓库相对路径在镜像内必然失效）
ok 5 005 build.sh 构建前镜像 common/ts→layered/context/common-ts（context 语义，参与 hash）
ok 6 006 仓库薄壳纯度：仅路径转发（无 jq/无内联解析，唯一 exec 出口）
ok 7 007 无第二套 extract-hosts 实现（TailscaleIPs 解析逻辑仅存 common/ts）
ok 8 008 入口 ts-cleanup 调用点为镜像内副本路径且 Dockerfile 有对应 COPY
ok 9 009 common/ts 副本可执行位：Dockerfile chmod 覆盖 .sh 与 ts-cli
ok 10-13 ts-entry 001-004（无 authkey 身份门控 / authkey up 成功 / up 重试缝「失败(1/30)→完成」 / serve 配置存在则声明生效）
ok 14 TL1 离线阳性：解析样例 status 输出 100.64.1.2 精确一行 + MagicDNS 去尾点
ok 15-20 TL2-TL7 # skip（环境性 SKIP：无 TS 凭证/无第二台 TS 设备/未设 LAN_PING_HOST）
========== devbox-ts 离线汇总: pass=20 fail=0 ==========
```

**③ 镜像内调用路径（脚本 grep，ts-common.bats 001–009 已逐条断言）** + **④ 引擎级 staging/hash 实证**：

```
$ mkdir -p layered/context/common-ts && cp -a "$REPO_ROOT/common/ts/." layered/context/common-ts/
$ ls layered/context/common-ts/   # create-node.sh down.sh extract-hosts.sh find-device.sh lib.sh
                                  # remove-node.sh tests ts-cli up.sh（可执行位随 cp -a 保留）
$ bash common/layered-image-build/scripts/hash.sh devbox-ts ts
ts-5c0b91f0eaae                   # context/common-ts 参与 hash，entry 解析与内容寻址打通
```

### 1.4 结论

TS-04 完成：devbox-ts 构建期经 context/ 语义携带 `common/ts` 真实副本进镜像，运行期按名（PATH）与符号链接双通道可调用；仓库薄壳退化为纯路径转发；`ts-lan.bats` 归属迁入本方案（GAP-02 落地）；G-06 测试入口与冒烟 bats 同步落地。**遗留**：①真实镜像构建未在 213 宿主执行（无外网拉取 tgz/基础镜像条件），`hadolint` 未安装——均**待执行**于 CI（`.github/workflows/devbox-ts-build.yml`）；②该 workflow `paths` 监听未含 `common/ts/**`（仓库根级文件超出本子代理授权域，登记待 lead/T-19 域收口）；③up 重试缝测试曾因垫片按 `$1` 匹配子命令误判（入口实为 `tailscale --socket=<path> up` 旗标先行形态）返工一次，垫片已改逐参数扫描（缺陷在垫片非入口，已在 1.2 记录）。

---

## 2. KEY-03 TS 凭证注入链对齐 common/config/credentials.sh

### 2.1 口径对齐设计（docs/19 登记名 × credentials.sh 三级通道）

| 凭证 | 登记注入名（docs/19，compose -e 注入） | 归一名（credentials.sh） | 文件指针 | 默认文件（渲染产物） |
| --- | --- | --- | --- | --- |
| authkey（#16） | `TS_AUTHKEY`（env 优先） | 同名经 `cred_channel_get` | `TS_AUTHKEY_FILE`（新增通道，KEY-03 前 entry 无文件通道） | `~/.config/devbox/tailscale-authkey` |
| apiKey（#17） | `TAILSCALE_API_KEY`（cleanup 首选，保持既有 compose 注入面不变） | `TS_API_KEY`（经 `cred_ts_api_key`） | `TS_API_KEY_FILE` | `~/.config/devbox/tailscale-api-key` |

- 通道语义统一为 credentials.sh 三级：**env → VAR_FILE/默认渲染路径 → manual（`ALLOW_CRED_PROMPT=1` 且 tty，容器运行态天然不触发）**；逐级落空保持既有守卫语义（authkey→身份门控仅启 tailscaled；apiKey→warn 跳过清理不阻塞）。
- 镜像内消费副本固定路径 `/opt/devbox/common/config/credentials.sh`（构建期 COPY）；测试缝 `DEVBOX_CRED_LIB`（env 可覆盖，默认镜像路径）供仓库形态用例直连真库。
- 向后兼容：credentials.sh 副本缺席时保留 env 直值（entry）与 `TS_API_KEY_FILE` 直读（cleanup）兜底，行为与 KEY-03 前一致。

### 2.2 改动清单

| 文件 | 性质 | 说明 |
| --- | --- | --- |
| `solutions/devbox-ts/scripts/build.sh` | 改 | staging 增 `common/config/credentials.sh → layered/context/credentials/`（context/ 语义，参与内容寻址） |
| `solutions/devbox-ts/layered/config/layers.yaml` | 改 | copy_entries 增 `context/credentials/`（KEY-03 注记） |
| `solutions/devbox-ts/dockerfiles/Dockerfile.ts` | 改 | 增 `COPY context/credentials/credentials.sh /opt/devbox/common/config/credentials.sh` |
| `solutions/devbox-ts/dockerfiles/ts-entrypoint.sh` | 改 | 凭证通道块：env `TS_AUTHKEY` 优先 → source credentials.sh `cred_channel_get TS_AUTHKEY TS_AUTHKEY_FILE ~/.config/devbox/tailscale-authkey`；`--authkey` 调用点与身份门控消息改走解析结果；头注补注入链文档注记 |
| `solutions/devbox-ts/tools/runtime/ts-cleanup.sh` | 改 | 凭证解析段：`TAILSCALE_API_KEY`（登记名）→ credentials.sh `cred_ts_api_key`（`TS_API_KEY` 归一名 → `TS_API_KEY_FILE` → 默认渲染路径）→ 文件直读兜底；判定四条/API 语义/S7 全未动；头注补注入链文档注记 |
| `solutions/devbox-ts/tests/ts-credentials.bats` | 新建 | KEY-03 断言 9 用例（staging 链/cleanup 四通道优先级/库级通道/entry 文件通道端到端/secret-scan） |
| `solutions/devbox-ts/tests/bin/curl` | 新建 | curl 垫片：记录请求 argv 后模拟不可达（`MOCK_CURL_REC` 指定记录路径） |
| `solutions/devbox-ts/tests/run-tests.sh` | 改 | 套件清单增 `ts-credentials.bats`；凭证卫生 unset 增 `TS_AUTHKEY_FILE`、`DEVBOX_CRED_LIB` |
| `solutions/devbox-ts/tests/ts-common.bats` | 改 | 007 扫描排除 `layered/`（staging 镜像副本为 gitignore 构建产物，非仓库实现） |

### 2.3 断言命令与输出摘录

**① bats 全绿**（29/29：ts-common 9 + ts-entry 4 + ts-credentials 9 + ts-lan 7）：

```
ok 14 001 KEY-03 staging 链：credentials.sh 进镜像（build.sh 镜像+layers 条目+Dockerfile COPY）
ok 15 002 cleanup env 优先（登记名 TAILSCALE_API_KEY 赢过 credentials.sh 归一名）
ok 16 003 cleanup 归一名通道：TS_API_KEY 经 credentials.sh cred_ts_api_key 取值
ok 17 004 cleanup 文件兜底：credentials.sh 缺席时 TS_API_KEY_FILE 直读仍在（向后兼容）
ok 18 005 cleanup 全空：跳过语义不变（warn 均缺失 + 一次性调用退出 0）
ok 19 006 credentials.sh 库级：TS_AUTHKEY 文件通道取值 + env 优先于文件
ok 20 007 entry 文件通道端到端：TS_AUTHKEY_FILE 经 cred_channel_get 喂 up（mock tailscale 记录 argv）
ok 21 008 entry env 优先回归：env 直值赢过 TS_AUTHKEY_FILE
ok 22 009 secret-scan（验收①）：方案内无裸凭证变量默认值/真实密钥形态
========== devbox-ts 离线汇总: pass=29 fail=0 ==========
```

**② secret-scan（验收①，grep 断言）**：`grep -rInE 'tskey-[a-z0-9]'` 与裸默认值模式（`(TS_AUTHKEY|TAILSCALE_API_KEY|TS_API_KEY|GH_TOKEN|TS_AUTHKEY_FILE)="?[A-Za-z0-9+/_-]{8,}`，限 *.sh/*.yaml/*.json）在 `solutions/devbox-ts` 全零命中。

**③ 引擎级 staging/hash 实证**：`cp common/config/credentials.sh → layered/context/credentials/` 后 `hash.sh devbox-ts ts` 由 `ts-5c0b91f0eaae`（TS-04 后基线）变为 **`ts-937a612dc7f8`**——新 copy_entries 如实进入内容寻址。

### 2.4 结论

KEY-03 完成：devbox-ts 双凭证（authkey/apiKey）注入链全部收敛到 credentials.sh 三级通道语义，docs/19 登记名保持不变（compose 注入面零改动），密钥零硬编码（scan 断言零命中）。**遗留**：①真实镜像内 source 路径 `/opt/devbox/common/config/credentials.sh` 待 CI 镜像构建后验证（本地无外网构建条件，**待执行**）；②README 注入链节随 G-07（DOM-02）落地；③测试返工记录：`VAR=x . file && cmd` 前缀赋值在 bash 默认模式不延续到后续命令（006 首跑失败根因，生产 env 本就导出可见，纯测试构造差异）；staging 镜像副本曾误伤 007 实现唯一性扫描（已排除 `layered/`）。

---

## 3 DOM-02 —— GAP-REQ-005 归属本链可执行差距逐条实施（2026-12-15）

任务书（m00001）：读 docs/GAP-REQ-005-devbox-ts-差距与待办.md，取归属本链可执行差距逐条实施；
待确认项跳过登记；GAP-01 渲染函数迁移挂 T-19 域——按 GAP 文档登记为 T-19 域（非本链），**未实施、已登记**。

### 3.1 实施清单与依据

| 差距/整改 | 处置 | 交付物 |
|---|---|---|
| GAP-02（ts-lan.bats 归属迁移） | **已完成**（随 TS-04 e5cb647 交付：唯一副本 solutions/devbox-ts/tests/ts-lan.bats、devbox-dsh/tests 移除+矩阵注记）；AGENTS.md §2.2 名册同步属仓库根域，超出本链权限，**登记待 T-18/主代理** | GAP 文档 GAP-02 行状态回填「部分完成」 |
| GAP-05（compose 双形态） | **部分完成**：可自决的「显式降格声明」已实施（docker-compose.yml 头注 + README §2/§7 指向宿主编排事实源）；形态统一随 REQ-004 裁决 | solutions/devbox-ts/docker-compose.yml 头注 |
| GAP-08（方案内文档族） | **部分完成**：README.md 承载方案内文档职能+互引预案注记；docs/ 编号族独立 vs 并入 devbox-ssh 待 K-2 拍板，**跳过登记**（拍板前不建 docs/） | GAP 文档 GAP-08 行状态回填 |
| GAP-01（渲染函数迁移） | **跳过登记**：GAP 文档明示归属 T-19 域（需求方批示），非本链 | GAP 文档 v1.2 修订说明 |
| GAP-03/04/09/10/06/07/11/12 | **跳过登记**：分别属宿主栈域/待 D 批示/部署壳域/待拍板/镜像升版批次/上游域/T-07 CI 域，均非本链可自决 | GAP 文档保持原状态列 |
| docs/16 G-04（devbox-dsh docs/ 最小集） | **已实施** | solutions/devbox-dsh/docs/{01-方案总览,03-验证记录,04-变更记录}.md（mcp-gw 01/03 样板形态） |
| docs/16 G-05（config 契约） | **已实施**：定向扫描 config/ 零真实凭证 PASS（token/secret/password/apikey/bearer/sk-/ghp_/github_pat 指纹，仅命中 maxTokens 类同名配置项与 README 自述行；cordis.patch.yml 密钥走 apiKeyEnv 间接引用） | solutions/devbox-dsh/config/README.md（文件清单/环境旋钮/凭证红线/端口漂移登记；G-05「example 占位模板」落地口径：Caddyfile `{$ENV:default}` 模板本体+apiKeyEnv，无渲染器故不另设渲染模板，已在该文件 §3 注记） |
| docs/16 G-06（devbox-ts tests） | **已执行**（TS-04 e5cb647，此前交付） | docs/16 §10 G-06 状态回填「已执行」 |
| docs/16 G-07（README+example） | **已实施** | solutions/devbox-ts/README.md（定位/结构/构建接入/凭证链/serve 双轨/测试/GAP 互引七节）+ solutions/devbox-ts/config/ts-serve.example.json（`<SERVE_UPSTREAM_PORT>` 占位） |

### 3.2 断言结果

1. **G-05 凭证核查**：`grep -rInE` 定向扫描 `solutions/devbox-dsh/config/`——真实凭证零命中（PASS）。
2. **example 占位断言**：`ts-serve.example.json` 含 `<SERVE_UPSTREAM_PORT>` 占位、不含任何真实值；
   JSON 语法经 python -c json.load 校验通过。
3. **devbox-ts bats 回归**：`bash tests/run-tests.sh` 29/29 pass fail=0（DOM-02 改动未触碰测试对象，
   回归确认）。
4. **devbox-dsh 容器矩阵**：待执行（需运行中 devbox-dsh 容器；勘查时点 213 宿主仅 devbox-ssh
   在跑且 unhealthy；已记入 solutions/devbox-dsh/docs/03-验证记录.md V1 占位）。
5. **docs/16 / GAP 文档回填**：§5.5 两行、§9.3 两行、§10 G-04~G-08、GAP-02/05/08 状态列均已按
   实际交付回填；附录 A 保持 2026-12-14 勘查快照不改写。

### 3.3 冲突与登记

- GAP-REQ-005 §4 d)「全部动作不 commit、留工作区由主智能体收口」与本链任务书「每任务一
  commit（三件套）」冲突；按任务书执行（feat/plan-side 分支内 commit，**未 push**），收口归
  主代理 main 合并时统一。此冲突已记入 GAP 文档 v1.2 修订说明。

### 3.4 结论与遗留

DOM-02 完成：G-04/G-05/G-07 新建交付、G-06 状态回填、GAP-02 部分完成回填、GAP-05/08 部分完成、
GAP-01/03/04/06/07/09/10/11/12 按归属跳过登记。**遗留**：①AGENTS.md §2.2 测试名册同步（仓库根域，
待 T-18/主代理）；②devbox-ts docs/ 编号族待 K-2 拍板；③GAP-04 端口基线待 D 批示；④devbox-dsh
容器矩阵测试待运行中容器；⑤README §3 所列 CI 域遗留（真镜像构建/hadolint/workflow paths）沿袭 TS-04 登记。

---
