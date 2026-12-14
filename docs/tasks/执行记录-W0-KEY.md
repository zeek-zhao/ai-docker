# 执行记录 W0-KEY（W0-6：KEY-01 三档制复核 + KEY-04 渲染时间戳公共件）

| 项目 | 内容 |
|---|---|
| 文档性质 | 执行记录（工程说明体，随任务批次归档） |
| 任务 | Wave-0 W0-6（实施计划-v2-20261214.md §5.5）：KEY-01 三档制复核落地 + KEY-04 渲染时间戳公共件最小实现 |
| 日期 | 2026-12-15 |
| 执行 | w0-key（实施子代理，lead 派单） |
| 仓库/分支 | ai-docker-main / feat/plan-common |
| 提交状态 | 改动待提交（派单约束禁止 commit/push，由 lead 按三件套纪律统一提交） |
| 授权文件域 | 根目录 19-Key统一管理规范.md（=docs/19）、common/render-lib.sh（新建）、common/tests/render-lib.bats（新建）、本文档 |

---

## 1 KEY-01 复核结论（docs/19 v1.1 三档制落地复核）

| 复核项 | 方法 | 结论 |
|---|---|---|
| 「[待补充]」轮换周期残留 | 全文 grep『待补充』 | **残留 0**。唯一命中为修订历史 v1.1 行叙述文字「……待补充占位标记全量回填」（历史记录，非占位残留） |
| 三档制回填完整性 | 通读 §5.2/§5.3/§5.4/§5.5 登记册与 §8.2 拍板表；awk 全表行列数检查 | 登记册 4 表共 34 行轮换周期列全部回填（S1 23 + S2 3 + S3 6 + 备份仓 2），无空列/畸形行；§8.2 三档表（档①SSH/密码类 90 天、档②API key 类 GH/TS 180 天、档③会话类随登出轮换）与 43 处「三档制」标注一致；原草案 365 天/180 天作废标注齐全（§5.2 #14/#19/#20、§8.2 SSH/VPN/面板密码类行） |
| docs/19 是否需小修 | 复核比对 | **无漏填，未改动**（文件维持 v1.1 原样，修订历史无需追加行） |

## 2 方案侧周期常量一致性复核（不一致项只记录，不改动）

方法：任务口径 `grep -rn '90\|180' solutions/*/tools` 与 `grep '90\|180' common/config/credentials.sh`，另加周期类变量名扫描（rotate/expir/valid_days 等）。

**不一致项清单：无（0 项）。** 全部命中均为端口/超时/样式/命名巧合，非轮换周期常量：

| 命中 | 判定 |
|---|---|
| solutions/devbox-dsh/tools/runtime/e2e-browser.mjs:55,103,107,108（18900/18990 端口、127.0.0.1） | 端口/IP 巧合 |
| solutions/devbox-ssh/tools/v21/verify:7（90-verify 文件命名） | 命名巧合 |
| solutions/devbox-ssh/tools/runtime/subscription.js:35,175、gen-mounts-doc.sh:30（7890、18900 端口） | 端口巧合 |
| solutions/magpie-gw/tools/gen-help.sh:116（max-width:900px）、verify-gw.sh:121（curl --max-time 90）、make-backup.sh/fetch-config.sh:21（SC1090） | 样式/超时/注释编号巧合 |
| solutions/mcp-gw/tools/render-config.py:73、mcp-suite/tools/render-config.py:101（gw_port 9000/9001） | 端口巧合 |
| common/config/credentials.sh | 无 90/180 命中（grep 退出码 1） |
| magpie-gw tools/tailscale/tests/tailscale.bats:75-79（KeyExpiry 读取） | 读取 TS 上游 key 到期时间（对应 docs/19 §5.2 #17「上游默认 90 天到期，以先到者为准」），非本地周期常量，与三档制无冲突 |

**未落地项（记录）**：方案侧凭证脚本（solutions/*/tools）与 common/config/credentials.sh 均无轮换周期常量，三档制执行口径未在脚本层落地——按实施计划属 KEY-02（三档周期检查脚本，Wave-0 后续组）与 Wave-1 方案侧接线，本轮只记录不改动。

## 3 KEY-04 交付（common/render-lib.sh 渲染时间戳公共件最小实现）

### 3.1 common/render-lib.sh（新建，4766 B）

| 函数 | 签名 | 语义 |
|---|---|---|
| `render_header` | `<方案名> [输出文件]` | 头部两行：`# generated: <方案名>@<主机名> <YYYY-MM-DD HH:MM>` + `# updated: <同格式时间戳>`（date +'%F %R'）。无输出文件→stdout；文件不存在→创建写入；已有 generated 行（更新场景）→**保留原 generated、刷新/补 updated**；无头部文件→前置追加两行。方案名缺失/写失败 return 1 |
| `render_mark_updated` | `<文件>` | 仅刷新 `# updated:` 行（sed 封装），generated 行与其余内容不动；文件缺失/无 updated 行 return 1（不盲插） |

主机名来源：`HOSTNAME` env 优先（可覆写，供测试与多机溯源），回退 `hostname -s`，再退 `unknown-host`。依赖 bash/coreutils/sed/awk/grep，零外部依赖。usage 注释见文件头。

### 3.2 common/tests/render-lib.bats（新建，3867 B，6 用例）

| # | 用例 | 断言要点 |
|---|---|---|
| 1 | ①④ 新渲染 stdout | 两行输出含 generated+updated，时间格式 `^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}$` |
| 2 | ② HOSTNAME 覆写 | `HOSTNAME=abc`/`HOSTNAME=zzz-9` 输出分别含 `@abc`/`@zzz-9`，来源随 env 变化 |
| 3 | ③ mark_updated | 旧时间戳 fixture 刷新后 generated 行与正文不动，updated 行已变且格式合规 |
| 4 | 更新场景 | 保留原 generated（旧主机名+旧时间戳），刷新 updated |
| 5 | 前置追加 | 无头部文件首部插入两行，原内容保留 |
| 6 | 负例 | 文件不存在/无 updated 行 return 1 |

### 3.3 运行输出摘录（2026-12-15 00:41，仓根 `bats common/tests/render-lib.bats`）

```
1..6
ok 1 ①④ 新渲染：无输出文件时输出到 stdout，含 generated+updated 且时间格式合规
ok 2 ② HOSTNAME env 覆写主机名生效（来源可溯）
ok 3 ③ render_mark_updated 只刷新 updated 行，不动 generated 行与其余内容
ok 4 render_header 更新场景：保留原 generated 行，刷新/补 updated 行
ok 5 render_header 前置追加：无头部文件在首部插入两行，原内容保留
ok 6 render_mark_updated 负例：文件不存在或无 updated 行 return 1
bats_exit=0
```

`bash -n common/render-lib.sh` 语法检查通过。**全 6 用例通过，退出码 0（已实际运行）。**

## 4 改动清单

| 文件 | 动作 | 说明 |
|---|---|---|
| common/render-lib.sh | 新建 | KEY-04 渲染时间戳公共件（render_header / render_mark_updated） |
| common/tests/render-lib.bats | 新建 | 6 用例，bats 直跑退出码 0 |
| docs/tasks/执行记录-W0-KEY.md | 新建 | 本文档 |
| 根目录 19-Key统一管理规范.md（docs/19） | **未改动** | 复核无残留、无漏填，维持 v1.1 |

真实性红线自查：三份新增/本记录文件均不含任何真实密钥值；未断言未执行的动作（方案侧接线、KEY-02 脚本均标注待执行）。

## 5 遗留问题（待执行，标注承接方）

1. **方案侧接线归 Wave-1**：各方案 render 脚本接入 render_header（KEY-04 验收「抽查各方案生成配置头部三要素」须待方案侧接线后抽查）。
2. **KEY-02 未做**（Wave-0 后续任务）：三档周期检查脚本 + weekly patrol 接线，落地后方案侧周期常量才有脚本层载体。
3. **common/README.md 未登记 render-lib.sh**（不在本轮授权文件域，待补登索引）。
4. **common/tests/ 位置与 AGENTS.md §2「测试随方案目录」的例外关系**：本轮依据实施计划 v1.3「公共件先行」编排（KEY-04 交付物=common 渲染公共件）由 lead 派单授权，建议在 docs/13 或 AGENTS.md 口径中确认该例外（待确认）。
