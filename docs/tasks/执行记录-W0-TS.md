# 执行记录-W0-TS（Wave-0 公共件链 TS 组）

> **任务来源**：`docs/tasks/实施计划-v2-20261214.md` §5.5 Wave-0，W0-2（迁移）/ W0-3（ts-cli 统一入口）/ W0-4（离线测试桩）。
> **执行者**：w0-ts（实施子代理）；**分支**：`feat/plan-common`（基线 HEAD `afdbb28`）。
> **记录时间**：2026-12-15T01:15:00+08:00。
> **约束遵守**：未执行 git commit/push（主智能体收口）；改动仅触及授权域（`common/ts/**`、`solutions/magpie-gw/tools/tailscale/**`、本记录）；真实密钥零入库（测试用 env 覆写，桩值为非真实占位串）。
> **环境事实**：bash 5.1.16 / bats 1.2.1 / jq / curl（/usr/bin）；宿主已装真实 tailscale（/usr/bin/tailscale，测试靠同名垫片遮蔽）；shellcheck 未安装（语法校验以 `bash -n` 全量为准，静态分析待 CI 环境补装，**待执行**）。

---

## 1. W0-2 迁移至 common/ts（TS-01）

### 1.1 改动清单

| 文件 | 性质 | 说明 |
| --- | --- | --- |
| `common/ts/lib.sh` | 新建（迁入） | 公共函数库；4 处适配见下 |
| `common/ts/up.sh` `down.sh` `create-node.sh` `find-device.sh` `remove-node.sh` | 新建（迁入） | cp 自 `solutions/magpie-gw/tools/tailscale/scripts/`，文件名不变 |
| `solutions/magpie-gw/tools/tailscale/scripts/*.sh`（6 件） | 改写为薄壳 | lib.sh 4 行纯 source；执行件各 6 行：定位 `common/ts` 绝对路径（上溯 5 级）+ 存在性检查 + `exec bash <path>/<同名>.sh "$@"` |
| `solutions/magpie-gw/tools/tailscale/README.md` | 头部补迁移说明 | 引注块新增 W0-2 迁移行 |

**lib.sh 适配差异（与迁移前唯一差异，已 diff 复核）**：
1. `TS_DIR` 改为库文件自身目录：`$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)`（`.dev.vars` 随库置于 `common/ts/`）。
2. `load_dev_vars`：env 优先——变量已存在时跳过 `.dev.vars` 回填（`[ "${!k+set}" = "set" ] && continue`）；`.dev.vars` 缺失为可选路径，不报错。
3. `ts_api`：`local ep="${TS_API_ENDPOINT:-https://api.tailscale.com/api/v2}"`（离线桩覆写点，缺省行为不变）。
4. 五执行脚本 source 行改 `BASH_SOURCE` 相对定位；`down.sh` 无参判定 `$1` → `${1:-}`（`set -u` 下裸跑崩溃修复，已实证：`bash -c 'set -euo pipefail; [ "$1" = "--container" ]'` 无参 → `unbound variable`）；提示语随路径微调。

**迁移保真**：四个函数签名 `load_dev_vars() / ts_api() / find_device_id() / retry_until()` 与迁移前 git HEAD 基线逐一 diff 一致（测试用例 004 断言）。调用契约不变：`solutions/magpie-gw/deploy/deploy-up.sh:301` 仍以 `bash "$GW_ROOT/tools/tailscale/scripts/create-node.sh" --name "$TS_NODE_NAME" --container magpie-gw-ts` 调用，经薄壳透传至 `common/ts/create-node.sh`。

### 1.2 断言命令与输出摘录

```
$ bash solutions/magpie-gw/tools/tailscale/scripts/up.sh --help
未知参数: --help          # 退出码 2 —— 迁移保真：原版 up.sh 即不支持 --help，
                          # 行为与迁移前一致；任务书括注允许以 mock env 端到端替代取证 ↓
$ TS_API_ENDPOINT=http://mock.invalid/api/v2 PATH=<tests/bin>:<tests>:$PATH \
    bash solutions/magpie-gw/tools/tailscale/scripts/find-device.sh mockhost
1111                      # 退出码 0；mock 请求日志：GET /tailnet/-/devices
```

薄壳双断言（mock.bats 用例 016/017/018，均 ok）：动态透传（find-device.sh 输出 ID、up.sh --container 端到端走 docker 垫片）+ 静态断言（每件 ≤14 行、含 `common/ts` 转发路径、无业务逻辑标志 `ts_api(/find_device_id(/load_dev_vars(`）。

### 1.3 结论

迁移完成、行为保真、薄壳零业务逻辑（静态 + 动态双断言通过）。**遗留**：无。

---

## 2. W0-3 ts-cli 统一入口（TS-02）

### 2.1 改动清单

新建 `common/ts/ts-cli`（bash，238 行）。子命令 11 个：

| 类别 | 子命令 | 实现 |
| --- | --- | --- |
| CLI 类（tailscale 二进制） | `up` `down` `create-node` `find-device` `remove-node` | 委托迁移脚本（`delegate()` 拦截 -h/--help 后 exec） |
| CLI 类 | `status` | 内联：`--container <名>` 走 docker exec（容器路径不加 sudo，213 实证 sudo 挂死）；本机路径走 `${TS_SUDO}` |
| API 类（Admin API） | `list-devices` `expire` `authorize` `rename` `routes` | 内联走 `lib.sh` 的 `ts_api`；`run_inline()` 同样拦截 -h/--help |

API 端点（按任务书 §5.5 定义）：`expire` = `POST /device/<id>/expire`；`authorize` = `POST /device/<id>/authorize`；`rename` = `POST /device/<id>/rename`（请求体 `name=<新名>`）；`routes` = `GET /tailnet/-/routes`；`list-devices` = `GET /tailnet/-/devices`（表格输出 NAME/ID/ADDRESSES/LASTSEEN，`jq @tsv` → `printf` 对齐）。

`resolve_id`：数字 ID 直用；节点名经 `find_device_id <名> 0` 解析（无重试，控制面延迟重试留给显式 `find-device`）。

> **⚠ 待复核注记（需求方决策项）**：`rename` 端点按任务书实现为 `POST /device/<id>/rename`；Tailscale 官方 Admin API 文档路径为 `POST /device/<id>/name`（迁移前 `common/ts/create-node.sh` 原版即用官方路径）。两者不一致，实施按任务书先行；如需对齐官方仅需修改 `ts-cli` 的 `cmd_rename` 一处（mock.bats 用例 010 需同步改断言路径）。

### 2.2 断言命令与输出摘录

```
$ bash common/ts/ts-cli --help
ts-cli — Tailscale 节点运维统一入口
用法: ts-cli <子命令> [参数]
      ts-cli <子命令> --help   查看该子命令用法
子命令:
  CLI 类（tailscale 二进制）   up / down / status ...
  API 类（Admin API）          list-devices / expire / authorize / rename / routes ...
（退出码 0，11 子命令全列）

$ bash common/ts/ts-cli expire 1111        # mock 桩下
[ts-cli] 已请求密钥过期: 1111              # 退出码 0；请求日志：POST /device/1111/expire
```

API 路径/方法断言（mock-curl 请求日志逐条比对，用例 006–011，均 ok）：`GET /tailnet/-/devices`、`POST /device/1111/expire`、`POST /device/2222/expire`（节点名 mockpeer → ID 解析）、`POST /device/3333/authorize`、`POST /device/3333/rename` body `name=<新名>`、`GET /tailnet/-/routes`。参数不足（010b）与未知子命令（003）退出码 2。

### 2.3 结论

入口可用、全子命令 help 齐备、API 请求路径/方法断言全过。**遗留**：rename 端点一致性待需求方复核（见 §2.1 注记）。

---

## 3. W0-4 离线测试桩（TS-05）

### 3.1 改动清单

| 文件 | 说明 |
| --- | --- |
| `common/ts/tests/run-tests.sh` | 官方入口：注入 `TS_TS_ROOT` / mock PATH / `TS_API_ENDPOINT` 桩基址 / `TS_API_KEY` 桩值；bats 汇总 fail=0 才退出 0 |
| `common/ts/tests/mock-tailscale` | tailscale 二进制桩：`status [--json] / ip / up / down / set / ping / logout / version` 输出桩（Self=mockhost ID 1111，Peer=mockpeer ID 2222） |
| `common/ts/tests/mock-curl` | curl 桩：解析 `-X/-u/-H/-d` 与 URL 路径回 JSON 桩；请求记入 `MOCK_CURL_LOG`；`MOCK_CURL_STATE` 设备表有状态（DELETE 生效模拟传播） |
| `common/ts/tests/bin/{curl,tailscale}` | 同名符号链接遮蔽层（→ `../mock-curl` / `../mock-tailscale`）——PATH 遮蔽要求文件名与命令同名，规范名 `mock-*` 不遮蔽，实证见 §3.3 |
| `common/ts/tests/{docker,sudo}` | docker / sudo 同名垫片（docker exec 转发 mock-tailscale；sudo 直通 exec） |
| `common/ts/tests/mock.bats` | 22 用例（编号 001–021，含 010b） |

**22 用例清单**：001 主 help 全列；002 十一子命令各自 --help；003 未知子命令 exit 2；004 lib.sh 签名基线 diff；005 `.dev.vars` 可选 + env 优先（双场景）；006–011 API 路径/方法六断言；012/013/020/021 CLI 透传（status --json、down 裸跑、status --container、find-device）；014 create-node 端到端（本机同名复用不重建）；015 remove-node 端到端（DELETE + 名称释放闭环）；016–018 薄壳透传 + 静态断言；019 `bash -n` 全量语法检查（common/ts 7 件 + 薄壳 6 件 + 垫片/桩 5 件）。

**§7.4 红线落实**：用例不依赖 `BATS_TEST_FILENAME`——实测 bats 1.2.1 会把测试文件复制到 `/tmp/bats-run-XXXX/` 再 source，`BASH_SOURCE` 指向临时副本、路径推导失真（复现实录：`BATS_DIR=/tmp/bats-run-1105407`）。tests 目录改由入口注入的 `TS_TS_ROOT` 推导，`git rev-parse --show-toplevel` 兜底；`$0` 分支仅对非 bats 直跑有效。

### 3.2 断言命令与输出摘录

```
$ bash common/ts/tests/run-tests.sh        # 官方入口，离线
...
ok 22 019 语法检查：bash -n 全部新改脚本退出码 0
========== common/ts 离线桩汇总: pass=22 fail=0 ==========
（退出码 0）
```

全量离线：无网络、无真实 tailscale、无 root 依赖。

### 3.3 调试实证（供其他 Wave-0 组参考的坑）

1. **PATH 遮蔽必须同名**：垫片名为 `mock-curl`/`mock-tailscale` 时即使 tests 目录排在 PATH 首位，`curl`/`tailscale` 仍命中 `/usr/bin` 真实程序（`command -v` 取证）；首轮跑测因此全部打到真实 curl（DNS 失败退出码 6）。修正为 `tests/bin/` 同名符号链接层后全绿。
2. **bats 1.2.1 复制测试文件**：`BASH_SOURCE` 失真 → 测试文件内一切路径推导必须走注入变量（§7.4 红线的技术根源，已复现并留档）。
3. **容器内 sudo**：213 环境 `docker exec` 后容器内本身 root，`sudo` 挂死——`ts-cli status --container` 与 `common/ts/up.sh --container` 路径均不加 sudo。

### 3.4 结论

离线全绿（22/22，入口退出码 0）。**待执行**：shellcheck 静态分析（宿主未装，待 CI 环境补装后执行）。

---

## 4. 遗留与移交（主智能体收口清单）

1. `rename` 端点一致性：任务书 vs 官方 API——待需求方复核（§2.1 注记）。
2. git add / commit / push：本记录覆盖文件共 16 个改动 + 3 个新增路径（`common/ts/` 7 件 + `common/ts/tests/` 8 件 + 薄壳 6 件改写 + README 1 处，另 `common/ts/extract-hosts.sh` 系 HEAD 已跟踪文件非本任务产物，未触碰）；工作区未提交。
3. BK-02 备份仓：未触碰（归另一代理，与本任务域无交集）。
4. 计划文本「十命令」与实作 11 子命令的差异（status 为 CLI 透传补充项）已在 `--help` 文案与本记录说明。

## 修订历史

| 版本 | 日期 | 说明 |
| --- | --- | --- |
| 1.0 | 2026-12-15T01:15:00+08:00 | 首次创建：W0-2/W0-3/W0-4 执行记录（迁移 + ts-cli + 离线桩 22/22 绿） |
