# 执行记录 W0-IMG（W0-7：IMG-03 GC 口径三处统一 + gc-tags 报表模式；W0-8：IMG-04 docs/01 停发 latest 条目改写）

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

| 项目 | 内容 |
|---|---|
| 文档性质 | 执行记录（工程说明体，随任务批次归档） |
| 任务 | Wave-0 W0-7 + W0-8（实施计划-v2-20261214.md §5.5）：IMG-03 GC 口径三处文档统一 + gc-tags.sh --report 报表模式（IMG-05 公共部分）；IMG-04 docs/01 停发 latest 条目改写（C-1） |
| 日期 | 2026-12-15 |
| 执行 | w0-img（实施子代理，lead 派单） |
| 仓库/分支 | ai-docker-main / feat/plan-common |
| 提交状态 | 改动待提交（派单约束禁止 commit/push，由 lead 按三件套纪律统一提交） |
| 授权文件域 | common/layered-image-build/scripts/gc-tags.sh、common/layered-image-build/tests/、docs/01-镜像管理规范.md、docs/20-解决方案统一设计规范.md、config/images-registry.yaml（GC 阈值引用处注记）、本文档 |
| 未改域 | 方案目录（solutions/）与 .github/workflows/（接线归 Wave-1）；workflow env KEEP 硬编码整改归 T-13/T-18 |

---

## 1 IMG-03：GC 口径三处 grep 前后对照（断言=三处数值一致 =3）

统一口径（docs/20 §4.1.11 既有表述）：**每 tag 通道独立计数滚动保留 3；CI 尾步 GC + weekly patrol 兜底；rolling 别名豁免；删除仅 CI 执行并记过程记录**。

| # | 位置 | 改前（grep 摘录，2026-12-14 基线） | 改后（本次） | 数值 |
|---|---|---|---|---|
| 1 | docs/20 §4.1.11（行 111） | 已是统一口径全文（「每 tag 通道独立计数滚动保留 3；CI 尾步 GC + weekly patrol 兜底；rolling 别名豁免；删除仅 CI 执行并记过程记录」） | 口径未改；行尾补 patrol 报表条款「patrol 巡检用 `gc-tags.sh --report` 只读输出『待清理镜像报表』（不删除，人工确认后另行清理，2026-12-15 W0-7 补）」 | **3** |
| 2 | docs/01 §11.1（行 278；旁证 §3 术语行 37、§4.4-1 行 70） | 「每个 tag 通道独立计数、滚动保留最新 **3** 个；KEEP 默认 3」——口径语义与 docs/20 §4.1.11 逐项对应（豁免=§11.1-2、触发=§11.2、删除仅 CI=§11.4-4） | 数值/口径未改（无不一致）；§11.2-2 与 §11.3 补 `gc-tags.sh --report` 报表模式说明 | **3** |
| 3 | config/images-registry.yaml defaults（行 46-48） | `solution_retention: { stable: 3, kit: 3, dev: 3 }`、`snapshot_retention: 3`、`cache_retention: 3`；行 40 注释「每 tag 通道滚动保留最新 3」 | 数值未改；注释补「**独立计数**」并对齐 docs/20 §4.1.11 引用；文件头注记同步（见 §4） | **3** |
| 旁证 | workflow env（不在授权域，未改） | `.github/workflows/devbox-ts-build.yml:77` `KEEP: '3'`；`devbox-dsh-build.yml:81` `KEEP=3`（tag-retention 尾步） | 未改（docs/20 遗留 #5 加复核注记） | **3** |

**断言结论：三处 grep 数值一致 =3，通过**（改前基线即一致，无「数值不一致处」需改值；本轮改动均为口径注记/报表说明类，未动任何数值）。方案 docs 引用处扫描：`solutions/magpie-gw/docs/upgrade-strategy.md:57`「版本号 tag 保留最近 3 个」同值（方案目录不在授权域，仅记录）。

修订历史：docs/01 v3.4 行 ×2（IMG-04 + IMG-03/W0-7）、docs/20 v1.2 行（W0-7）、docs/20 遗留 #5 复核注记、登记册头 v1.0.1 注记。

## 2 gc-tags.sh --report 报表模式（IMG-05 公共部分，W0-7）

### 2.1 交付面

| 项 | 内容 |
|---|---|
| 调用 | `bash gc-tags.sh --report`（可选 `GH_TOKEN`/`GC_PKG`/`KEEP`/`GC_PROTECT_REGEX` 同现行） |
| 行为 | **只读零 DELETE**：列版本→逐 tag 通道归类（rolling 别名与保护正则豁免；快照 `stable-*`/`kit-*`；开发 `dev-<分支>`；缓存 `layer-<family>`（去 hash12）；`latest` 停发通道残留（docs/10.3 §4，列待清理）；数字 run_number 等归「未归类」）→ 每通道按 created_at 降序保留 KEEP（默认 3）→ 输出 markdown「待清理镜像报表」 |
| 表列 | 镜像:tag / 所属通道 / 最后更新时间 / 到期判定（按每通道保留 3 规则）/ 建议动作（5 列） |
| 行序与汇总 | 到期（待清理）在前→保留→豁免；末行 `[gc-report] <pkg>: 共 N tag —— 保留 X，删除 Y，豁免 Z` |
| 默认模式 | **无 --report 行为不变**（API 分页→保护过滤→created_at 降序保留 KEEP→DELETE；仅 CI 场景真实删除，脚本既有语义）；新增 `GC_VERSIONS_FILE` 测试注入（跳过 API 直读同构 JSON，仅 bats 用）；未知参数 FATAL 退出码 2 |
| 用法注记落点 | gc-tags.sh 文件头、docs/20 §4.1.11、docs/01 §11.2-2/§11.3、登记册 CI 读取点 gc 注释 |

### 2.2 报表输出样例（离线 fixture，GC_PKG=devbox-ssh，7 同通道快照+1 别名）

```markdown
| 镜像:tag | 所属通道 | 最后更新时间 | 到期判定（按每通道保留 3 规则） | 建议动作 |
|---|---|---|---|---|
| `devbox-ssh:stable-20261204-0100` | 快照（stable-*） | 2026-12-04T01:05:00Z | 到期（通道内第 4 新，超出保留 3） | 人工确认后另行清理 |
| `devbox-ssh:stable-20261203-0100` | 快照（stable-*） | 2026-12-03T01:05:00Z | 到期（通道内第 5 新，超出保留 3） | 人工确认后另行清理 |
| …（stable-20261202/0101 两行同判定，略） |
| `devbox-ssh:stable-20261207-0100` | 快照（stable-*） | 2026-12-07T01:05:00Z | 保留（通道内第 1 新，≤保留 3） | 无需动作 |
| …（第 2/3 新两行，略） |
| `devbox-ssh:ts` | 豁免（保护正则） | 2026-12-08T01:05:00Z | 豁免（保护正则命中） | 豁免，不清理 |

[gc-report] devbox-ssh: 共 8 tag —— 保留 3，删除 4，豁免 1（--report 仅输出报表不删除；待清理行经人工确认后另行清理，docs/01 §11.2-2）
```

## 3 测试（common/layered-image-build/tests/）

### 3.1 gc-report.bats（新增，8 用例）

离线原理：`GC_VERSIONS_FILE` 注入 fixtures/gc/versions-*.json（与 REST /versions 同构）+ PATH 前置 curl 桩记录 DELETE 调用。

| # | 用例 | 断言要点 |
|---|---|---|
| 1 | 表头恰 5 列 | `\| 镜像:tag \|` 行 awk 计列=5；列名含「到期判定（按每通道保留 3 规则）/建议动作」 |
| 2 | 7 同通道快照计数 | 汇总 `保留 3，删除 4，豁免 1`；到期行 4/保留行 3/豁免行 1；到期行完整单元格匹配（含时间与建议动作） |
| 3 | 行序 | 表体首行=第 4 新（stable-20261204-0100，到期行排最前） |
| 4 | 只读 | --report 运行后 curl 桩 DELETE 计数=0 |
| 5 | 无 --report 零报表 | 无 `\|` 表格行、无「待清理/建议动作/gc-report」提示（不误删提示） |
| 6 | 默认删除语义不变 | `候选 4，保留最近 3`、`完成（候选 4，保留最近 3）`、DELETE 恰 4 次 |
| 7 | 合规包零待清理 | `保留 2，删除 0，豁免 2`；无到期行、无清理建议（不误删提示） |
| 8 | 参数守卫 | `--bogus` 退出码 2、报「未知参数」、零 DELETE |

### 3.2 运行结果（已执行）

`bash tests/run-tests.sh`（run-tests.sh 已扩为 `bats tests/engine.bats tests/gc-report.bats`）：

```
1..20
ok 1..12  engine.bats 12 用例（全绿，未受影响）
ok 13..20 gc-report.bats 8 用例（全绿）
```

**20/20 全绿**（engine 12 保持全绿 + 新增 8）。

## 4 IMG-04：docs/01 停发 latest 条目改写（C-1，docs/10.3 §4 已拍板）

| 条目 | 改前 | 改后 |
|---|---|---|
| docs/01 §6.3 标题（行 120） | 「稳定版通道：`stable` 与 `latest` 取舍（建议，待裁定 §13-K1）」 | 「稳定版通道：`stable` 与 `latest` 取舍（已拍板，docs/10.3 §4）」 |
| docs/01 §6.3 结论句（行 122） | 「**建议采用 `stable`，停用 `latest`**」 | 「**采用 `stable` rolling，停发 `latest`**（2026-12-14 C-1 拍板，docs/10.3 §4-1；docs/20 §4.1.6。原『建议，待裁定 §13-K1』的通道取舍就此关闭；过渡期是否双推的排期余项仍挂 §13-K1/R1）」 |
| docs/01 §13-K1（13.4 表） | 「建议 `stable`（§6.3）；裁定后定 `latest` 停推时点」 | 「**通道取舍已拍板关闭（2026-12-14 C-1，docs/10.3 §4）：稳定版 rolling=stable、停发 latest（§6.3 已转正）**；余项=过渡期双推排期与停推时点（§6.3/R1）」 |
| 登记册注释（config/images-registry.yaml 通道门禁注记） | 「仅 main 可发：stable / latest（过渡，待裁定 §13-K1）/ 日期快照…」 | 「latest 已拍板停发（2026-12-14 C-1，docs/10.3 §4；docs/01 §6.3 v3.4），过渡期双推排期余项挂 §13-K1」（注释注记，数据行未变） |
| 文档头 | 版本 v3.1/日期 2026-12-14 | 版本 v3.4/日期 2026-12-15（补齐 v3.2/v3.3 后未同步的头字段） |

**断言（已执行）**：`grep -n "发布 latest|推 latest|采用.*latest|发 latest" docs/01` 并滤除「停/废/止/双推/停发」语境后 **exit 1=零残留**；全文余 37 处 `latest` 均属豁免类（mirror 原样保留条目、§10.2 现状勘查表、§12 决策记录「废弃 latest」、遗留/风险/双推过渡语境、以及「通道名禁用 latest」的禁止性表述）。

## 5 修订历史留痕清单

| 文件 | 行 |
|---|---|
| docs/01-镜像管理规范.md | v3.4 ×2（IMG-04 转正行；IMG-03/W0-7 复核+报表注记行） |
| docs/20-解决方案统一设计规范.md | v1.2 ×1（§4.1.11 报表条款+#5 复核注记） |
| config/images-registry.yaml | 头注 v1.0.1 注记行（updated_at→2026-12-15；数据行未改） |

## 6 遗留与移交（Wave-1 / 待执行）

| # | 事项 | 归属 |
|---|---|---|
| 1 | patrol 工作流 `.github/workflows/ghcr-gc.yml` 接线 `--report`（weekly+dispatch，首观察期 dry-run） | Wave-1 / P5（docs/01 §13.2-E1、docs/10.3 §9 设计既有） |
| 2 | 默认删除模式仍为「按版本全局计数保留 KEEP」，与「每通道独立计数」口径的实现级差异——报表模式已按通道判定；删除路径按通道计数的整改随 ghcr-gc 接线一并对齐（本轮授权域外，workflow 不可改） | Wave-1 / T-13·T-18 |
| 3 | workflow env KEEP 硬编码 → 登记册 defaults 收敛（AN-09） | T-13/T-18 域批（实施计划既有安排） |
| 4 | 过渡期双推 `latest`+`stable` 的排期与停推时点（docs/01 §13-K1 余项） | 待需求方确认（原 K1 余项，非本轮拍板范围） |

## 7 真实密钥声明

本轮全部文件无真实密钥；测试用 PAT 为字面假值 `bats-fake-pat-not-a-real-key`（仅离线桩路径，不触网）。
