# 执行记录-W1-SIDE（实施计划-v2 · W1-SIDE 链）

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
