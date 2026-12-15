# T-05 · docs/01 §9 解决方案镜像通道迁移与引用侧切换（不含引擎层 tag）

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

| 字段 | 内容 |
|---|---|
| 目标 | 按 docs/01 §9.2/§9.3 迁移映射执行解决方案类镜像通道迁移与引用侧切换：devbox-ssh/-kit latest→stable 双推过渡、magpie-gw-deploy-kit run_number→stable+kit 快照、magpie-gw 业务镜像补产出 stable 通道、mcp-gw final→stable/dev、引用侧 compose/deploy-state 改 stable 并修复悬空 |
| 来源 | `docs/01-镜像管理规范.md` §6.2 通道矩阵、§9.2 #4/#5/#7/#8/#9、§9.3 #14/#15/#16/#17、§9.4 迁移原则、§10.2-1/2/3、§13 R1/R2/R5、K1/K5 |
| 前置依赖 | 无硬 T 前置（双推过渡可先行）；**与 T-08/T-09 同文件协调**：workflow 改名与通道改造不叠加同窗口（R5 单窗口原则），建议在 T-08 之后执行改造段 |
| 并发组 | Batch 2 启动勘查与双推准备；改造段落 Batch 3（T-08 后） |
| 建议执行方式 | 主智能体串行（涉及 rolling 指针切换，禁止 CI 并发互踩） |
| 涉及文件范围 | `.github/workflows/devbox-ssh-build.yml`、`.github/workflows/magpie-gw-build.yml`、`.github/workflows/mcp-gw-build.yml`、`solutions/devbox-ssh/docker-compose.yml`、`solutions/devbox-dsh/docker-compose.yml`、`solutions/devbox-ts/deploy-state` 模板、`config/images-registry.yaml`（tags.current 回填）、`docs/01`（修订历史 + §9 进度注记） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. #4/#5：`devbox-ssh`、`devbox-ssh-kit` main 通道 `latest`+`YYYYMMDD` → `stable`+`stable-<YYYYMMDD>` 双推过渡（§13-R1：双推同 digest → 稳定后停推 latest；停推时点挂外部 K1 裁定）。
2. #7：`magpie-gw-deploy-kit` 无条件推 `latest`+`<run_number>` → `stable` + `kit-<UTC 到分>` 快照（滚动 3）并挂 GC 尾步（存量清理量按 E5 勘查结论）。
3. #8：`magpie-gw-build` 补业务镜像产出 `stable`+`stable-<时间>`（main）与 `dev-<分支>`（§10.2-3），消除「业务镜像无 tag 产出」状态（L3 前半）。
4. #9：`mcp-gw-build` 增设 main 门禁，全分支 `final-<UTC>` → main `stable`+`stable-<时间>`、分支 `dev-<分支>`（§10.2-2）。
5. 引用侧：#14 devbox-ssh compose `devbox-ssh:latest`→`:stable`；#15 devbox-dsh compose 两处悬空 `:latest`→`:stable`（修复 L4）；#16 devbox-ts deploy-state 模板 `TS_IMAGE :ts`→`:stable`（修复别名引用，§13-R2 同窗口）；#17 devbox-stack manifest `GATEWAY_IMAGE :gw` 悬空——随 T-03 移除关闭，本任务仅验收联动。
6. `config/images-registry.yaml` 各条目 `tags.current` 同步回填；docs/01 修订历史追加。
7. 每包通道切换一次性单窗口完成（§9.4-3）；别名类引用与通道切换同窗口（§9.4-2）。

## 验收标准

- [ ] 上述各包 main 产 tag 形态符合 §6.2 矩阵（stable/快照/dev-<分支>），GHCR 可核。
- [ ] `solutions/devbox-dsh/docker-compose.yml` 与 devbox-ts deploy-state 模板中无 `:latest`/`:ts` 悬空或别名引用（grep 断言）。
- [ ] 双推过渡期内 `latest` 与 `stable` 同 digest（manifest 比对），停推后有 K1 批示依据。
- [ ] `magpie-gw:stable` 由 CI 实际产出且可拉取。
- [ ] `config/images-registry.yaml` 与实际通道一致；docs/01 §9 各行进度注记回填。
