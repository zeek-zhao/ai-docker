# T-12 · 五库批次二：副本收敛与切正源（合并 docs/14 P2 下沉路线）

| 字段 | 内容 |
|---|---|
| 目标 | 引用方切换：①副本-1 mcp-gw 删 `tools/lib/` 双副本、4 消费点改候选链直连；②副本-2 devbox-ssh `lib/` 分叉和解与切正源（挂外部拍板）；③BK-1~BK-4 泛化件下沉 `common/backup/`；④CFG-1 validate-backup-config 下沉消第二套 cfg_get；⑤G-22 备份实现收敛声明。与 docs/14 §7 P2 下沉路线互为引用，冲突以 docs/13 + docs/13 §9 为准并回写 docs/14 |
| 来源 | `docs/13.1-备份与快照库.md`（副本-1/副本-2、BK-1~4、TS-6）；`docs/13.2` CFG-1；`docs/14-重复代码清理方案.md` §7 P2；`docs/16` §10 G-22；`docs/13` §9 批次二 |
| 前置依赖 | T-11（批次一件在位，尤其 credentials.sh）；**外部待确认**：副本-2 devbox-ssh lib/ 和解方向（git 通道上游化）拍板——未拍板前副本-2 子项不启动，其余子项可先行 |
| 并发组 | Batch 2（T-11 后；与 T-13 可并发但同方案文件分先后：建议本任务先于 T-13 触碰 devbox-ssh/mcp-gw） |
| 建议执行方式 | 子代理并发可（mcp-gw 与 devbox-ssh 两域分派；同方案内串行） |
| 涉及文件范围 | `solutions/devbox/common/backup/`（`push`、`fetch` 新件）、`solutions/devbox/common/config/validate` 类件、`solutions/mcp-gw/tools/lib/`（删除）、`solutions/mcp-gw/tools/{fetch-config,make-backup,fetch-legacy}.sh`、`solutions/mcp-gw/tests/config-gov.bats`、`solutions/devbox-ssh/lib/`、`solutions/devbox-ssh/entrypoint.sh`（`:52` 陈旧注释清理，TS-6）、`solutions/magpie-gw` 对应消费点、`docs/13.1/13.2`、`docs/14`（回写）、`docs/16`（G-22 回填） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. BK-1~BK-4：`config-push.sh`→`common/backup/push`、`config-fetch.sh`/`fetch-config.sh`→`common/backup/fetch`、`make-backup.sh` 渲染引擎级泛化部分→`push`（schema 生成留方案侧）；**bk_push_file 返回值恒为 commit sha 红线不变**（本地快照返回值问题随和解一并消除）。
2. 副本-1：`git rm solutions/mcp-gw/tools/lib/backup-lib.sh config-lib.sh`；`tools/fetch-config.sh:12`、`tools/make-backup.sh:11`、`tools/fetch-legacy.sh:12`、`tests/config-gov.bats:84` 四消费点改为候选链直连（`/kit/common/` → `entrypoint` 相对路径 → `solutions/devbox/common/` 三级）。
3. 副本-2（待拍板后）：devbox-ssh `lib/` 与 common 正源和解（对齐 bk_push_file 语义），切正源后保留 `/kit/common/` 嵌入、删除 `lib/backup-lib.sh`；`entrypoint.sh:52` 陈旧注释一并清理（TS-6）。
4. CFG-1：validate-backup-config 下沉，消除 mcp-gw 第二套 cfg_get 配置读取逻辑，改调 common 正源。
5. G-22：备份实现收敛声明写入 docs/16（指向 common 正源 + devbox-ssh kit 内嵌为唯一保留项）。
6. 回归：全仓 `grep -rn "backup-lib\|config-lib"` 确认除 common 正源、kit 内嵌登记与历史留痕外零副本；引用方冒烟（docs/13 §10.2）逐方案执行并记录。

## 验收标准

- [ ] 全仓 `grep -rn "backup-lib\|config-lib"` 活性命中仅剩 common 正源与文档/留痕（断言输出核对）。
- [ ] mcp-gw 4 消费点直连候选链且 `bats solutions/mcp-gw/tests/config-gov.bats` 全绿。
- [ ] `bk_push_file` 契约（返回 commit sha）在 common 正源与两引用方一致（抽验同输入同返回形态）。
- [ ] 引用方冒烟记录覆盖 mcp-gw、devbox-ssh、magpie-gw 三处（docs/13 §10.2 清单）。
- [ ] docs/14 §7 P2 行回写对齐 docs/13 口径；docs/16 G-22 回填。
