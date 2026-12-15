# docs/tasks/ —— 治理任务并行拆分总索引
> v23 路径注记（2026-12-15）：本目录为历史执行记录存档，正文保持原状；文中旧顶层路径按 v23 结构整理映射（规范类收 docs/规范/，方案类收 docs/方案/ 四件套）。


> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

> 生成口径：本轮（2026-12-14）对治理体系全部「待执行实施任务」做并行拆分。
> 状态口径：初始全 pending（诚实性红线，见仓库根 `AGENTS.md` §3.5）；执行状态随
> 波次回填，核对记录见 `执行核对-20261214.md`、`执行核对-20261215.md`
>（2026-12-15 夜间批：IMG/KEY/BK/TS/DOC/DOM 六域 W0+W1 落地，commit 见核对报告）。

## 1 定位与分工（目录名冲突说明）

- 用户点名目录 `docs/tasks/`。仓库惯例是 `docs/<两位序号>-<中文名>.md` 编号文档族；
  `tasks/` 为**目录型计划拆分区**，不占用文档编号序列，与既有 `issues/` 目录同级分工：
  - `issues/` = **执行记录**（事实发生后的留痕，如 `issues/v20/E2-阶段A.md`）；
  - `docs/tasks/` = **计划拆分**（事前计划：任务编号 / 依赖 / 并发组 / 验收标准）。
  任务执行产生的记录仍按纪律写入 `issues/` 与各方案 `docs/过程记录.md`。
- 本 README 与 T-*.md 的变更不要求追加 docs/04 式修订历史，但状态变更须原地更新状态列。

## 2 任务总索引表

| 编号 | 名称（文件） | 来源主线 | 前置依赖 | 并发批次 | 状态 |
|---|---|---|---|---|---|
| T-01 | `T-01-cleanup-pre.md` | docs/14 P0 | 无 | Batch 1 | done（16ea764+d4e4ad0） |
| T-02 | `T-02-retire-mcp-suite.md` | docs/14 P1+P4、docs/10 P6 | T-01 | Batch 2 | pending |
| T-03 | `T-03-devbox-stack-removal.md` | docs/18 S1~S6 | 外部 D-1~D-4 批示 | Batch 2 | done（16ea764） |
| T-04 | `T-04-devbox-stack-followup.md` | docs/18 S7+S8 | T-03、外部 D-2/D-3 | Batch 3 | pending |
| T-05 | `T-05-image-channel-migration.md` | docs/01 §9/§10.2 | （改造段在 T-08 后） | Batch 2→3 | pending |
| T-06 | `T-06-engine-layer-prefix.md` | docs/01 §7.3 | T-05、外部 K4 | Batch 3 | pending |
| T-07 | `T-07-ci-p0-survey.md` | docs/10 P0 | 无 | Batch 1 | done（16ea764） |
| T-08 | `T-08-ci-p1-naming.md` | docs/10 P1 | T-07 | Batch 2 | pending |
| T-09 | `T-09-ci-p2-p3-release-trigger.md` | docs/10 P2+P3 | T-08、≥1 周观察 | Batch 3 | pending |
| T-10 | `T-10-ci-p5-p7-policy.md` | docs/10 P5+P7 | T-09 | Batch 4 | pending |
| T-11 | `T-11-commonlib-batch1.md` | docs/13 §9 批次一 | 无 | Batch 1 | done（16ea764） |
| T-12 | `T-12-commonlib-batch2-copy.md` | docs/13 §9 批次二、docs/14 P2 | T-11、外部和解拍板（副本-2） | Batch 2 | pending |
| T-13 | `T-13-deploy-shell-templating.md` | docs/14 P3、docs/13.3 KIT-1/3/4 | T-11 | Batch 2 | pending |
| T-14 | `T-14-commonlib-batch3-upgrade.md` | docs/13 §9 批次三 | T-12+T-13、外部案 A 拍板 | Batch 3 | pending |
| T-15 | `T-15-engine-to-common.md` | docs/10.5（进行中）、docs/13.5 CI-4 | 迁移主体进行中 | Batch 1 登记→Batch 4 收口 | done 主体（16ea764，收口挂 Batch 4） |
| T-16 | `T-16-restore-sh-adaptation.md` | docs/15 §4.9/§4.10 | 无 | Batch 1 | done（7f69818） |
| T-17 | `T-17-registry-ci-readpoints.md` | docs/01 §14.3 | T-07（name-check）、T-09（gc/release-publish） | Batch 4 | pending |
| T-18 | `T-18-rectify-devbox-family.md` | docs/16 G-01~08/12/13/20/23/24 + 拍板项 GAP-03/GAP-04（域 A devbox-ssh + 域 B devbox-dsh/ts + 引擎/全局） | 无硬依赖（联动协调见任务文档；GAP-04 与实施计划-v2 Wave-IMG 同批） | Batch 1 | pending（已拍板四域拆分 2026-12-14 B-10，任务书 v1.1） |
| T-19 | `T-19-rectify-magpie-mcpgw.md` | docs/16 G-14~19 + 渲染归属迁移（docs/10.5 引用修正余量）（域 C magpie-gw + 域 D mcp-gw/渲染归属） | T-12/T-13 协调、G-17 挂 T-04（K-1）；引擎接入联动实施计划-v2 Wave-IMG | Batch 3 | pending（已拍板四域拆分 2026-12-14 B-10，任务书 v1.1） |
| T-20 | `T-20-key-rotation.md` | key-management.md → docs/19 | 外部 docs/19 产出完成 | 挂外部时点 | pending |

## 3 依赖关系图

```mermaid
flowchart TD
    subgraph EXT[外部前置（非 T 任务）]
        EXT_D["D-1~D-4 批示（docs/18）"]
        EXT_A["案 A / 副本-2 和解拍板"]
        EXT_K["K-2 / K-4 拍板"]
        EXT_19["docs/19 产出（进行中）"]
    end

    T01[T-01 cleanup-pre] --> T02[T-02 retire-mcp-suite]
    EXT_D --> T03[T-03 devbox-stack-removal]
    T03 --> T04[T-04 devbox-stack-followup]
    T03 -. G-17/K-1 .-> T19

    T07[T-07 ci-p0-survey] --> T08[T-08 ci-p1-naming]
    T08 -. 单窗口协调 .-> T05[T-05 image-channel]
    T05 --> T06[T-06 engine-layer-prefix]
    EXT_K -. K4 .-> T06
    T08 --> T09[T-09 ci-p2-p3]
    T09 --> T10[T-10 ci-p5-p7-policy]
    T07 --> T17[T-17 registry-readpoints]
    T09 --> T17
    T10 --> T17

    T11[T-11 commonlib-batch1] --> T12[T-12 commonlib-batch2-copy]
    T11 --> T13[T-13 deploy-shell-templating]
    EXT_A -. 副本-2/案A .-> T12
    EXT_A -. 案A .-> T14
    T12 --> T14[T-14 commonlib-batch3]
    T13 --> T14
    T12 -. G-19/G-17 协调 .-> T19[T-19 rectify-magpie-mcpgw]

    T15[T-15 engine-to-common 衔接]
    T16[T-16 restore-sh]
    T18[T-18 rectify-devbox-family]
    EXT_K -. G-08/K-2 .-> T18
    EXT_19 --> T20[T-20 key-rotation]
```

## 4 并发批次建议

**Batch 1（全可并发，write scope 互不重叠）**：
T-01（退役前置删除）· T-07（CI P0 勘查+名册）· T-11（五库批次一新件）·
T-15（引擎→common 衔接登记）· T-16（三方案 restore.sh）· T-18（devbox 系整改）·
T-20（密钥轮换，挂 docs/19 时点）。
纪律：T-16 与 T-18 同在 `solutions/devbox-ssh`（tests/ 相邻），如由子代理并发须确认子路径不重叠，否则 T-16 先行。

**Batch 2（依赖 Batch 1 对应产出）**：
T-02（待 T-01）、T-03（待外部批示）、T-08（待 T-07）、T-12（待 T-11 + 和解拍板）、
T-13（待 T-11；同方案文件建议 T-12 先）、T-05 准备段（勘查与双推准备）。
串行原因：AGENTS.md §2.1 名册由 T-07 与 T-02 一次编辑完成；workflow 文件改名（T-08）与通道改造（T-05 改造段）不叠加同窗口（docs/01 §13-R5）。

**Batch 3（依赖 Batch 2）**：
T-04（待 T-03）、T-05 改造段（待 T-08）、T-06（待 T-05，§9.4-4 单窗口）、
T-09（待 T-08，内含 ≥1 周双轨观察）、T-14（待 T-12+T-13 + 案 A 拍板）、T-19（待 T-12/T-13 协调）。

**Batch 4（收尾观察）**：
T-10（待 T-09，内含 1 周全量观察）、T-15 收口、T-17（待 T-09/T-10）。

**关键串行链**（不可并发压缩）：
1. T-01 → T-02（退役删除链）
2. T-03 → T-04（devbox-stack 移除链，前置外部批示）
3. T-07 → T-08 → T-09 → T-10（docs/10 CI 改造主链）
4. T-11 → T-12 / T-13 → T-14（五库三批次链）
5. T-05 → T-06（镜像通道 → 引擎前缀，单窗口统筹）
6. T-09 / T-10 → T-17（CI 改造 → 登记册读取点接入）

## 5 执行纪律

- 每任务完成须回填任务文档状态列与对应源文档（docs/14 §9 表、docs/13 §9 批次表、
  docs/16 §10 G 行、docs/01 §9/§13、docs/18 §8.1 S 表）。
- 同一 workflow 文件 / AGENTS.md §2.1 属热点文件：并发任务不得同时写同一热点，
  以各任务「涉及文件范围 + 前置依赖/协调注记」为准。
- 引用 docs/10 拆分一律写目标路径 `docs/10.x`；密钥规范写 `docs/19`。
- 全部任务在执行前保持 pending；未执行的验收项不得标注「已验证」。

## 6 工程遗留问题

以下问题在拆分勘查中确认存在、但不由单一 T 任务完全闭合，需持续跟踪：

1. **外部拍板件积压**：D-1~D-4（docs/18）、案 A 与副本-2 和解（docs/13）、
   K-2（devbox-ts 文档归并）、K-4（级联重建策略）、K-6（mirror 类 GC 纳入）均为
   需求方待确认项，对应任务（T-03/T-12/T-14/T-06/T-18/T-10）在批示前不得启动相应子项。
2. **在产文档竞态**：docs/10 正拆分为 10.1~10.5、docs/19 产出中——本目录任务引用
   均写目标路径；若拆分结构变化（如 10.5 不存在），T-15/T-17 的引用须回改。
3. **热点文件双写风险**：`AGENTS.md` §2.1（T-02/T-07/T-08）、各 build workflow
   （T-05/T-08/T-09/T-10/T-17/T-18）在并发执行期需人工锁窗口，计划未内置自动互斥。
4. **观察期硬时序**：T-09（≥1 周）与 T-10（1 周）含两个观察窗口，全链最短日历时长
   ≈2~3 周，无法被并行压缩，排期时须预留。
5. **v20 冻结层与 devbox 包退役远期债**：docs/01 §13-K2 的 devbox 包退役与 v20
   冻结层清理属远期裁定，本轮任务（T-06）只做通道迁移与登记，不闭合退役。
6. **部署宿主不可达场景**：T-04 A4、T-16 devbox-ssh 宿主形态勘查依赖部署宿主访问；
   不可达时只能登记「待执行（需求方抽查）」，不得代为断言。
7. **kit 内嵌副本的最终形态**：devbox-ssh `/kit/common/` 内嵌是唯一保留副本（G-22），
   其与 common 正源的同步机制（构建期固化）在 T-12/T-14 后仍需一次端到端核对。
