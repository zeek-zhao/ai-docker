# 文件浏览器挂载 / 目录方案（v9 已落地口径）

> 分支：`deploy/workbuddy` · 适用服务：DevBox 内置 **filebrowser**（导航页「文件共享」卡片）
> 更新：2026-12-06（v9 迭代：三类挂载 + 聚合视图落地，删除旧的"建议做法"章节）· 维护人：zeek.zhao

## 1. 现状（v9 已落地，不再是建议）

filebrowser 以**单实例聚合根**暴露三类目录，网页内一眼可见、权限标注清晰：

| 聚合子目录 | 容器内实际路径 | 宿主来源 | 权限 |
|----|----|----|----|
| `data/` | `/home/dev/data` | `start-devbox.sh` 的 `DATA_DIR`（默认 `solutions/devbox/data`） | **可写** |
| `workspace/` | `/workspace` | `WB_WORKSPACE_DIR` 显式指定；空值不挂载（Q4） | **可写** |
| `workbuddy/` | `/home/dev/workbuddy` | `WB_HOST_BROWSE_DIR` 显式指定；空值不挂载（Q4） | **只读**（Q2） |

- 服务进程：`filebrowser -d /home/dev/.filebrowser/filebrowser.db -a 127.0.0.1 -p 8081 -b /file-share -r <聚合根>`
- 聚合根：`FILEBROWSER_ROOT` 可配（默认 `/home/dev/files`），entrypoint 启动时按实际存在的目录 **bind mount** 落位
  （实测：filebrowser 对逃逸根目录的软链一律 403，软链聚合不可用；bind 需 CAP_SYS_ADMIN，本部署具备，
  失败时软链占位并告警）
- 网关路由：Caddy `handle /file-share/*` → `127.0.0.1:8081`；公网入口 `https://<域名>/file-share/`（同域复用登录态）
- **只读双保险**：第一道=挂载层 `:ro`（start-devbox.sh / compose.workbuddy.yml）；第二道=entrypoint `mount -o remount,ro,bind`（需 CAP_SYS_ADMIN，失败由挂载层兜底）

## 2. 挂载配置（两条启动链路同源，v9 O2 收敛）

`docker run`（`start-devbox.sh`）与 compose 叠加（`compose.workbuddy.yml` / `compose.workspace.yml`）使用**同一组变量名**：

```bash
# workspace 工作目录（rw）——空值 = 不生成挂载行
WB_WORKSPACE_DIR=/abs/host/workdir

# 宿主浏览目录（ro，严禁 /）——空值 = 不挂载
WB_HOST_BROWSE_DIR=/abs/host/browse-dir

# 重启容器生效（宿主侧脚本改动无需等镜像）
./scripts/start-devbox.sh
```

- local 场景（Q4）：默认只挂 `data`；`compose.local.yml` 末尾提供可选叠加示例（注释形式）
- entrypoint 启动时为挂载点建目录、对齐属主（`mountpoint -q` 判断，已挂载则跳过 chown，绝不递归扫宿主）

## 3. 关键约束与注意事项

1. **权限对齐**：容器 `dev` 用户与宿主 `HOST_UID/HOST_GID` 对齐（`start-devbox.sh` 自动传 `id -u/-g`，可覆盖）。宿主目录属主即容器内属主，无需手动 chown。
2. **不要挂载敏感目录**：宿主 `/root`、`/etc`、`.ssh`、`*.key`、`.env`、git 凭据等**绝不可**挂进可被网页访问的 filebrowser，即便只读——分享链接持有者可浏览。
3. **公网暴露面**：filebrowser 与导航页同域、共用登录态。把它当作「公网可达的文件入口」对待，**只放可公开的文件**。
4. **容器重建持久化**：只有被 `-v` 挂载的目录会持久（`data` 必挂；`workspace`/`workbuddy` 按需）。
5. **聚合视图验证**：容器内 `ls -la /home/dev/files/` 应看到与实际挂载一致的软链；写入探测见 `tests/mounts.bats`（MV3/MV4/MV5）。

## 4. 快速命令参考

```bash
# 宿主 → 数据目录写文件
echo hi > <DATA_DIR>/hello.txt

# 容器内查看聚合视图
docker exec -u dev workbuddy-devbox ls -la /home/dev/files

# 挂载断言（容器内 bats）
solutions/devbox/tests/run-tests.sh workbuddy-devbox mounts.bats

# 重启 devbox（挂载变更后，宿主侧）
supervisorctl restart workbuddy-devbox

# 浏览器入口
https://<PUBLIC_HOST>/file-share/
```

## 5. 历史方案归档说明

v9 之前的 §3/§4/§5「方案 A/B/C 建议做法」与 §7「推荐落地步骤」已删除：其内容分别对应现在的
「直接写 data」「WB_HOST_BROWSE_DIR 挂载 + :ro」「聚合根软链」，均已落地为默认行为，无需手动操作。
