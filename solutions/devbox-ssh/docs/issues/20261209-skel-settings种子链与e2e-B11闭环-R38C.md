# 20261209 skel settings.yaml 种子链闭环与 e2e B11 修复（R38C，含 CI 验证与镜像清理）

> 编号：R38C · 日期：2026-12-09 · 维护人：zeek.zhao
> 提交：`e894404`（已推 main，CI run 48241231073 构建中）；前置 `0d22e94`（run 48236801809 success）、`757a048`（run 48233122777 success）
> 性质：**settings.yaml「丢失」不是丢失——是 dsh web 启动时正常导入改名（`.imported`）**；补种链本身有效，e2e B11 断言口径错误。

## 1. 现象

- e2e B11 权限守卫在容器重建后报 `settings.yaml=missing`，但 `settings.yaml.imported` 存在且保留原 mtime。
- 多轮「补种静默失效」：60-dsh 阶段循环未产出任何补种日志，人工执行同命令却 rc=0。

## 2. 根因（三层叠加）

1. **DSH web 启动导入**：dsh web 首次启动把 `~/.dsh/settings.yaml` 导入并改名为 `settings.yaml.imported`（属正常消费，非丢失）。B11 只认 `settings.yaml`，故恒红。
2. **单文件 bind mount inode 陈旧**：宿主 `sed -i`/`rw_edit` 采用 write+rename 更换 inode，运行中容器的单文件 bind mount 仍指向旧 inode——容器内看到的是旧脚本，造成「改了没生效」假象；`restart`/`force-recreate` 重新解析挂载路径后取到新文件。本次多个误判源于此。
3. **补种时序**：10-base（无条件 `cp -an` skel→home + `.dsh` 逐文件补种）在迁移块之前执行即已成功；60-dsh 的迁移后补种循环因 `_dst` 已存在而幂等跳过（`[ ! -e ]` 为假，无日志），并非失效。

## 3. 修复（e894404）

- `entrypoint.d/60-dsh.sh`：R38C 补种改为**显式逐文件**（不依赖 glob），置于迁移块之后每次 boot 幂等执行：`[ -f skel ] && [ ! -e dst ] → cp -a + chown dev:dev + chmod 600 + log`。
- `tools/runtime/e2e-browser.mjs` B11：patch×3=dev:664、`.credentials.yaml=dev:600` 必检；`settings.yaml` 允许缺失，但 `settings.yaml` 与 `settings.yaml.imported` **至少其一须存在**，存在时须 600:dev。
- `tests/MATRIX.md`：Tailscale 入口 IP 更新为 devbox 节点实测值 `100.96.211.21`。
- 运营：宿主 `docker image prune`（dangling + unused>24h + builder>48h）回收 **~185GB**（镜像 310→11，55.47GB/活跃 7）；容器全部 healthy 无损。

## 4. 验证

| 项 | 方法 | 结果 |
|---|---|---|
| e2e 浏览器 | force-recreate 后容器内 `node /usr/local/share/devbox/tools/runtime/e2e-browser.mjs`（3 入口） | **26/26 全绿**（连续两轮） |
| bats | 容器内 `bats tests/*.bats` | **131/131 全绿** |
| CI | run 48233122777（757a048）/ 48236801809（0d22e94） | 均 **success**；R36 验证完成 |
| weekly 手动触发 | REST dispatch local-ci.yml on main | HTTP **204**（R37 触发验证完成） |
| settings.yaml 链路 | boot 日志 `R38 skel 补种`→迁移→dst=Y→web 导入 `.imported` | 全链路打通 |

## 5. 遗留与边界

- web 导入后的 `.imported` 为 644（RF-007 守卫不纳管改名后副本），属消费残留，接受现状。
- R36（deps-drift 版本错位）已核实 CI 绿；R37（size-gate attestation manifest 数值失真）触发链路已验证，解析修正另行迭代。

## 6. 教训（lesson learned）

1. 单文件 bind mount 的容器内文件不随宿主 rename 更新——验证挂载脚本必须 force-recreate。
2. 幂等守卫 `[ ! -e ]` 静默跳过要有「跳过原因」日志，否则无法区分「补种失效」与「无需补种」。
3. e2e 断言须区分「文件缺失」与「文件被下游正常消费（改名/迁移）」。
