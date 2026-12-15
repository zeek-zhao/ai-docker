# T-06 · docs/01 §7.3 引擎 layer- 前缀改造与缓存层迁移（级联重建窗口）

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

| 字段 | 内容 |
|---|---|
| 目标 | 分层构建引擎内容 tag 加 `layer-` 前缀并废弃缓存层滚动别名：改造引擎三脚本 tag 生成逻辑，联动各方案 layers.yaml 上游引用字符串，完成 devbox 包 v21 通道迁移，登记 K4 级联重建成本结论 |
| 来源 | `docs/01` §7.3 现状→目标差异表、§7.4 各方案缓存层盘点、§9.2 #10/#11/#12/#13（层 tag 部分）、§9.4-4、§13-K2/K4/R3/R4 |
| 前置依赖 | T-05（解决方案通道迁移先行，§9.4-4 统筹：前缀改造与通道/包退役不同窗口串行）；外部待确认 K4（全量重建 vs 引擎「tag 方案版本」隔离参数） |
| 并发组 | Batch 3（T-05 通道切换稳定后启动；勿与 T-10 ci-policy 改造同窗口） |
| 建议执行方式 | 主智能体串行（哈希级联触发全量重建，属高成本单窗口动作） |
| 涉及文件范围 | `solutions/layered-image-build/scripts/hash.sh`、`scripts/lib.sh`（`layered_content_tag()`）、`scripts/build-layer.sh`（别名/末层时间快照逻辑）、`solutions/devbox-ssh/layered/config/layers.yaml`、`solutions/devbox-ts/layered/config/layers.yaml`、`solutions/devbox-dsh/layered/config/layers.yaml`、`solutions/mcp-suite/layered/config/layers.yaml`（若未随 T-02 删除则不适用）、`docs/01`（§7.3/§9/§13-K4 回填） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. 内容 tag：`<层名>-<hash12>` → `layer-<层名>-<hash12>`（`hash.sh` 输出、`lib.sh` `layered_content_tag()` 拼接同步）。
2. 滚动别名：删除缓存层 rolling 别名逻辑（`build-layer.sh` ALIAS_PUSH 对缓存层的 `docker tag <内容tag> <层名>` 分支）；解决方案通道别名（stable/dev）不受影响。
3. 时间快照：末层 `dsh-<yyyymmdd>-<hhmm>` 类 → `layer-<层名>-<yyyymmdd>-<hhmm>`（保留 3）。
4. 上游引用联动：各方案 layers.yaml `from_layer` tag 字符串加前缀；devbox-ts/devbox-dsh `from_external: devbox:ssh` 按 R3 先改清单（digest 锁定或 layer 内容 tag），防止 devbox 包退役断链。
5. #11：devbox 包 `v21-<hash>`+`:v21` 通道迁 `devbox-ssh:layer-app-<hash>`；v20 冻结层（`core-/toolchain-/base-/ssh-<hash12>`，BASE_LAYER_TAG digest 锁定）**不改名不动**（K2 远期裁定后另批）。
6. K4：登记级联影响评估结论——上游 tag 字符串入哈希 → 首轮一次性全量重建的时长/配额成本，或采用引擎「tag 方案版本」隔离参数；结论回填 docs/01 §13-K4。
7. 切换单窗口执行（§9.4-3/4）；v20 冻结层 digest 沿用不变。

## 验收标准

- [ ] 改造后构建产物缓存层 tag 全部形如 `layer-<层名>-<hash12>`（抽验 ≥2 个方案各 1 层）。
- [ ] GHCR 缓存层无 `<层名>` rolling 别名新增；存量别名按窗口清理计划登记。
- [ ] 下游层哈希级联重建完成且各方案 verify/bats 全绿（或 K4 隔离参数方案下哈希不级联并有结论行）。
- [ ] devbox-ts/devbox-dsh 构建引用无 `devbox:ssh` 断链（R3 关闭）。
- [ ] docs/01 §13-K4 结论回填；§7.3 差异表逐行状态更新。
