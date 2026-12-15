# tools/ —— magpie-gw 脚本区（docs/规范/16 §4.2.3 三分区口径）

本目录按 `docs/规范/16-代码解决方案设计规范.md` §4.2.3 分区管理：共享逻辑放
`common/`（config-lib.sh / backup-lib.sh），方案脚本按用途入下述分区，
**禁止分区外平铺**（T-19 G-15 整改落地，2026-12-15）。

## 分区清单

| 分区 | 用途 | 脚本 |
|---|---|---|
| `runtime/` | 运行时与在役自检 | `gen-help.sh`（帮助页生成）、`quality-check.sh`（质检报告）、`redeploy-gw.sh`（重发布）、`verify.sh`（服务自检）、`test-mcp.sh` / `test-models.sh`（联调探针） |
| `ops/` | 运维（备份/还原/配置） | `fetch-config.sh`（备份仓拉取）、`make-backup.sh`（全量备份推送）、`validate-backup-config.sh`（快照校验）、`restore.sh`（一键还原适配层，docs/规范/15 §4） |
| `build/` | 构建期 | `gen-magpie-plugin-list.sh`、`plugin-version-match.sh`（分层构建引擎消费） |
| `tailscale/` | TS 薄壳包（自包含 scripts/tests，W0-TS 形态） | 见其 README.md |

## 更名映射（G-15）

- `tools/verify-gw.sh` → **`tools/runtime/verify.sh`**（2026-12-15 更名并入
  runtime 分区；旧名 `verify-gw.sh` 退役，容器内同步为
  `/kit/tools/runtime/verify.sh`。历史文档中出现的旧名按本映射读取。）

## 历史口径豁免

`solutions/magpie-gw/docs/过程记录.md` 等历史记录文档中出现的
`tools/<平铺名>.sh` 为当时口径的历史事实，不追溯改写。
