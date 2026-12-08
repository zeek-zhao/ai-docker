# RF-006 / E5 —— DSH→Magpie 链路专项报告（v18 三容器架构）

文档编号：RF-006-E5 · 版本 v1.0 · 2026-12-09 · 维护人：zeek.zhao
验证环境：本地 10.22.67.213 9999 双链路（devbox + devbox-magpie + devbox-ts 三容器，全部 healthy）

## 1. 链路拓扑与关键配置

- magpie sidecar：`deploy-up.sh` 先起 devbox-ts（healthy）→ devbox-magpie（volume magpie-data:/data，bind data/.dsh 与 data:/mnt/devdata）→ devbox（healthcheck 依赖 magpie）。
- key 链：deploy-state.yaml（本地未跟踪）`magpie_web_key/magpie_gateway_key`（32-hex）→ compose env → magpie serve；gen-services-md.sh 读 `/var/lib/devbox/magpie-web-key` 生成 SERVICES.md 即用链接；DSH 供给链读 `/var/lib/devbox/magpie-gateway-key` 注入 Bearer。

## 2. 实测证据（2026-12-09 00:40，均为真实执行）

| 项 | 命令/断言 | 结果 |
|---|---|---|
| 网关供给链 | devbox 内 `curl -H "Authorization: Bearer $(cat /var/lib/devbox/magpie-gateway-key)" http://127.0.0.1:3425/v1/models` | **200** |
| 浏览器面板 | e2e E6 `/magpie/?k=<web key>` 导航词命中 | **8/12（PASS）** |
| MCP 网关穿透 | e2e E7 `GET /v1/models` 经 9999 网关 | **200 JSON（PASS）** |
| DSH 检测 shim | `/data/bin/dsh --version`→0.2.1，Agents 页可见 DSH | 正常（v17 机制沿用） |
| library 桥接 | bats RF-BRIDGE1~3：AGENTS.md/PROJECT.md 托管块、skills 两技能齐备属主 dev | **3/3 ok** |
| 备份闭环 | magpie-backup.sh 真实上传（新卷根布局） | **201**，产物 backup/magpie/magpie-backup-20261209-003614.tar.gz.enc |

## 3. 本次修复项（链路相关）

1. magpie 容器 entrypoint 三处静默退出（E2BIG / 两处 `[ ] &&` 链）——6c1d7a7。
2. E6 key 贯通（CI GITHUB_ENV + 容器内覆盖 + SERVICES.md 重刷）——19e8489。
3. magpie-backup/restore 卷根布局对齐 0.1.59xx——本次提交。
4. deploy-state magpie key 强制 ≥16 字符（magpie 硬校验），本地文件不入仓库。

## 4. 残留与建议

- magpie 每次启动全量重装插件（plugin list 的 `loaded` 键未被幂等脚本识别，pre-existing）：不影响功能，仅拖慢启动约 40s，建议后续 node 脚本兼容 `loaded` 键。
- MG4/MG6（面板点更新自动化）保持显式 SKIP，按 REAL-HOST.md R12 真机执行。
