# T-14 · 五库批次三：平铺迁目录 + 案 A 升格件

| 字段 | 内容 |
|---|---|
| 目标 | 批次三收口：①`common/backup-lib.sh`→`common/backup/`、`common/config-lib.sh`→`common/config/` 平铺迁目录，同批同步全部候选链/Dockerfile COPY/Actions 上下文（6.1 同批约束）；②新建 `common/lib.sh` 总入口；③案 A 升格件：`common/tests/run-tests.sh` 最小入口、`common/AGENTS.md` 裁剪声明、`common/README.md` 总览生效确认 |
| 来源 | `docs/13-基础库共享.md` §9 批次三、§6.1 同批约束、§7 案 A/案 B；`docs/13.5` §5.2 |
| 前置依赖 | T-12 + T-13（全部引用方切换完成后方可目录化）；**外部待确认**：案 A（common/ 原地升格，推荐）拍板——未拍板前本任务不启动 |
| 并发组 | Batch 3（T-12/T-13 完成后；挂案 A 批示） |
| 建议执行方式 | 主智能体串行（跨目录迁移 + 多引用点同步，一次完成防断链） |
| 涉及文件范围 | `solutions/devbox/common/**`（目录迁移 + `lib.sh` + `tests/run-tests.sh` + `AGENTS.md` + `README.md`）、`solutions/mcp-gw/deploy-kit/Dockerfile`、`solutions/devbox-ssh/deploy-kit/Dockerfile`（COPY 路径）、`.github/workflows/devbox-ssh-build.yml:104` 邻域（Actions 上下文）、8 个直连候选链消费点、`docs/13`（批次三状态回填） |
| 状态 | pending（未开始，待案 A 拍板） |

## 任务内容（全部待执行）

1. 平铺迁目录：`backup-lib.sh` → `common/backup/` 下归位、`config-lib.sh` → `common/config/` 下归位；**同批**（一次 PR）：8 个直连候选链消费点路径同步、两方案 deploy-kit Dockerfile `COPY common/ /kit/common/` 覆盖核对、`.github/workflows/devbox-ssh-build.yml` Actions 上下文路径核对（docs/13 §6.1 同批约束，禁分批断链）。
2. 新建 `common/lib.sh` 总入口（source 各子域件的统一入口，幂等加载）。
3. 案 A 升格件：`common/tests/run-tests.sh` 最小入口（shellcheck/bats 汇总，供 CI-2 调用）；`common/AGENTS.md` 裁剪声明（common/ 作为共享库的边界声明）；`common/README.md` 总览核对生效。
4. 全链验证：kit 构建冒烟 + 三方案引用方冒烟（docs/13 §10.2）重跑并记录。

## 验收标准

- [ ] `common/backup-lib.sh`、`common/config-lib.sh` 不存在，其内容在 `common/backup/`、`common/config/` 下可寻址。
- [ ] 8 个直连候选链三级全部可达（`test -f` 逐点断言记录）。
- [ ] 两 deploy-kit 构建成功且容器内 `/kit/common/` 树结构与迁后目录一致。
- [ ] `common/lib.sh`、`common/tests/run-tests.sh`、`common/AGENTS.md` 在位且 run-tests.sh 本地可跑。
- [ ] docs/13 §9 批次三状态回填；冒烟记录覆盖全部引用方。
