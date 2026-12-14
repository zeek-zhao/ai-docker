# T-13 · 部署壳模板化（docs/14 P3 + docs/13.3 KIT-1/KIT-3/KIT-4）

| 字段 | 内容 |
|---|---|
| 目标 | 部署壳公共化：①新建 `common/deploy-lib.sh`（du_config_probe / du_env_render / du_compose_up / du_health_check + DU_* 钩子）；②KIT-1 `Dockerfile.kit.template` 占位符模板统一两方案 deploy-kit；③KIT-3 `installer-lib.sh` installer 公共函数抽取；④KIT-4 `deploy-up.template` 并按迁移序 mcp-gw→devbox-ssh→magpie-gw 薄壳化（magpie 428 行最后，ERR trap/SKIP_UP=1 上移） |
| 来源 | `docs/14-重复代码清理方案.md` §8 P3；`docs/13.3-kit打包库.md` §6/§8（KIT-1/KIT-3/KIT-4）；`docs/13` §9 批次二 |
| 前置依赖 | T-11（KIT-2 smoke.sh 在位）；**口径协调前置**：docs/14 P3（deploy-lib 四函数）与 KIT-3/KIT-4（installer-lib/deploy-up.template）件设计重叠，实施前先对齐两文档（冲突以 docs/13.3 为准并回写 docs/14） |
| 并发组 | Batch 2（与 T-12 可并发；同方案文件（mcp-gw/devbox-ssh/magpie-gw deploy 面）建议 T-12 先、本任务后） |
| 建议执行方式 | 主智能体串行（三方案迁移有既定顺序） |
| 涉及文件范围 | `solutions/devbox/common/deploy-lib.sh`（新建）、`solutions/devbox/common/deploy/{Dockerfile.kit.template,installer-lib.sh,deploy-up.template}`（新建）、`solutions/mcp-gw/deploy-kit/Dockerfile`、`solutions/devbox-ssh/deploy-kit/Dockerfile`、`solutions/mcp-gw/deploy/deploy-up.sh`、`solutions/devbox-ssh` 部署入口、`solutions/magpie-gw/deploy/deploy-up.sh`（薄壳化）、`docs/14`（P3 回写）、`docs/13.3`（状态回填） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. 口径对齐：docs/14 §8 P3 与 docs/13.3 §6 逐条比对，形成单一件清单（deploy-lib vs installer-lib 职责边界），回写 docs/14。
2. deploy-lib 四函数落地（config 探测 / env 渲染 / compose up / 健康检查），方案特异逻辑经 DU_* 钩子注入，不改写行为语义。
3. KIT-1：两方案 deploy-kit `Dockerfile` 改为渲染自 `Dockerfile.kit.template`（占位符：方案名/入口文件/COPY 清单）；kit 镜像重新构建验证与改造前产物功能等价。
4. KIT-3：installer 公共函数抽取为 `installer-lib.sh`，具体抽取范围在实施时按两方案 installer 实际重合度定稿并记入 docs/13.3。
5. KIT-4：`deploy-up.template` 建立后按 docs/14 P3 顺序薄壳化——mcp-gw → devbox-ssh → magpie-gw（magpie 428 行最后：ERR trap、SKIP_UP=1 干跑入口等通用逻辑上移模板，方案差异留薄壳）。
6. 每方案薄壳化后跑冒烟（KIT-2 smoke + deploy 面验证），通过再进入下一方案。

## 验收标准

- [ ] `common/deploy-lib.sh` 四函数 + 钩子机制与 docs/14 §8 表逐项一致。
- [ ] 两方案 deploy-kit Dockerfile 由模板渲染生成，构建成功且 kit 冒烟全绿。
- [ ] `solutions/magpie-gw/deploy/deploy-up.sh` 行数显著收敛（薄壳形态）且 SKIP_UP=1 干跑行为与改造前一致（记录）。
- [ ] 三方案迁移顺序记录在案，每步冒烟通过后才推进。
- [ ] docs/14 §8 P3 与 docs/13.3 KIT 条目状态回填一致，无两套并存口径。
