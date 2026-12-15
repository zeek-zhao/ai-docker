# tools/ —— mcp-gw 脚本区（docs/规范/16 §4.2.3 三分区口径）

本目录按 `docs/规范/16-代码解决方案设计规范.md` §4.2.3 分区管理：共享逻辑放
`common/`（config-lib.sh / backup-lib.sh），方案脚本按用途入下述分区，
**禁止分区外平铺**（T-19 G-19 整改落地，2026-12-15）。

## 分区清单

| 分区 | 用途 | 脚本 |
|---|---|---|
| `runtime/` | 运行时与在役自检 | `render-config.py`（配置渲染）、`verify.py` + `verify.sh`（http/mcp JSON-RPC 探针引擎与入口）、`supervisord.conf`（进程托管样例） |
| `ops/` | 运维（备份/还原/配置） | `init-config.sh` + `init-config.py`（交互生成/legacy 迁移）、`fetch-config.sh`（备份仓拉取）、`fetch-legacy.sh`（旧 mcp-suite 快照拉取）、`make-backup.sh`（快照推送）、`restore.sh`（统一还原入口，docs/规范/15 §4） |
| `build/` | 构建期 | `validate-config.sh`（结构/端口路由冲突/占位符指纹校验） |

## 平铺 → 分区映射（G-19，2026-12-15）

- `tools/render-config.py` → **`tools/runtime/render-config.py`**
- `tools/verify.py` / `tools/verify.sh` / `tools/supervisord.conf` → **`tools/runtime/`**（容器内同步为 `/opt/mcp-gw/tools/runtime/`）
- `tools/init-config.sh` / `tools/init-config.py` / `tools/fetch-config.sh` / `tools/fetch-legacy.sh` / `tools/make-backup.sh` / `tools/restore.sh` → **`tools/ops/`**
- `tools/validate-config.sh` → **`tools/build/validate-config.sh`**
- `tools/lib/backup-lib.sh` → **删除**（分叉副本退役，改直引 `common/backup-lib.sh` 探测链：`HERE/common`、`HERE/../common`、`HERE/../../common`、`/kit/common` 四候选；T-19/BK-01，2026-12-15）
- `tools/lib/config-lib.sh` 保留（T-12 与 common 收敛协调，暂留方案侧）

历史文档中出现的平铺路径按本映射读取。
