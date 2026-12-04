# 文件浏览器挂载 / 目录方案

> 分支：`deploy/workbuddy` · 适用服务：DevBox 内置 **filebrowser**（导航页「文件浏览器」/「文件共享」卡片）
> 更新：2026-12-02 · 维护人：zeek.zhao

## 1. 现状（当前实际配置）

| 项 | 值 |
|----|----|
| 服务进程 | `filebrowser -d /home/dev/.filebrowser/filebrowser.db -a 127.0.0.1 -p 8081 -b /file-share -r /home/dev/data` |
| 网关路由 | Caddy `handle /file-share/*` → `127.0.0.1:8081` |
| 公网入口 | `https://<域名>/file-share/`（同域，复用分享链接鉴权 + DevBox 登录态） |
| 浏览根目录（容器内） | `/home/dev/data` |
| 宿主挂载源 | `/workspace/ai-docker/solutions/devbox/data` |
| 挂载方式 | `-v $DATA_DIR:/home/dev/data`（读写 rw） |
| 目录属主 | `ubuntu:ubuntu`（UID/GID 1000，与容器 `HOST_UID=1000 HOST_GID=1000` 对齐） |
| 当前内容 | 空目录（0 字节） |

即：**浏览器里看到的「/」= 宿主 `/workspace/ai-docker/solutions/devbox/data`**。上传/新建的文件落在这里，容器重建不丢失。

## 2. 需求澄清

「挂载 / 目录」通常指下面三类诉求，方案不同：

1. **改变浏览器根目录**（filebrowser 能看到哪些目录）
2. **增加宿主→容器挂载**（把宿主其它目录纳入 filebrowser）
3. **多目录 / 多视图**（同时浏览多个不同来源）

下面分别给出方案，按推荐度排序。

---

## 3. 方案 A（推荐）：保持单根，往数据目录里放内容

**做法**：不改配置，只把想浏览的东西放进 `DATA_DIR`。

- 宿主直接写：`/workspace/ai-docker/solutions/devbox/data/`
- 或从容器内写：`docker exec -u dev workbuddy-devbox sh -c '... > /home/dev/data/xxx'`
- 也可在 filebrowser 网页里直接上传/新建

**优点**：零改动、零风险、权限天然对齐（UID 1000）。
**适用**：绝大多数「我就是想有个能传文件、看文件的地方」场景。
**无需重启容器**。

---

## 4. 方案 B：增加宿主只读挂载（浏览宿主现有目录）

**场景**：想让 filebrowser 只读浏览宿主的某个现成目录（如项目代码、日志），不允许改。

**做法**：在 `start-devbox.sh` 的 `docker run` 里增加一个或多个 `-v`，并调整 filebrowser 的 `-r` 根。

### 4.1 单目录替换根

修改 `start-devbox.sh`：

```bash
# 新增：额外浏览目录（宿主路径）
EXTRA_DIR="${DEVBOX_EXTRA_DIR:-/workspace}"
...
  -v "$DATA_DIR:/home/dev/data" \
  -v "${EXTRA_DIR}:/home/dev/browse:ro" \      # :ro 只读，保护宿主数据
```

然后让 filebrowser 根指向 `/home/dev/browse`——但 filebrowser 由镜像 entrypoint 启动，`-r` 参数写死在镜像里。两种处理方式：

- **方式一（改环境变量，若镜像支持）**：查 entrypoint 是否暴露 `FILEBROWSER_ROOT` 之类变量（见 §6）。
- **方式二（起第二个 filebrowser 实例）**：用独立容器/进程挂只读目录，占用另一路径（如 `/browse`），不动原实例。见方案 C。

> ⚠️ 只读挂载务必加 `:ro`。否则网页里的删除/覆盖会直接改到宿主文件。

---

## 5. 方案 C（最灵活）：数据目录做「挂载点聚合」

**场景**：既要可写的 `data`，又要只读看宿主其它目录，互不干扰。

**做法**：在宿主准备一个聚合目录，用符号链接或 bind mount 汇集：

```bash
AGG=/workspace/ai-docker/solutions/devbox/data
mkdir -p "$AGG"
# 软链到宿主其它位置（注意：软链目标须在容器内可见——需同样挂进去）
ln -s /host-mnt/project "$AGG/项目代码"
```

配合 `docker run` 增加：

```bash
  -v "/workspace:/host-mnt/project:ro" \   # 宿主项目目录只读挂入
```

这样浏览器里 `data/` 下会出现「项目代码」入口（只读）。

**注意**：filebrowser 默认**不跟随符号链接跳出根目录**到未挂载路径；目标必须也 bind 进容器且落在可访问路径内。软链方案需实测确认（见 §6 验证步骤）。

---

## 6. 关键约束与注意事项

1. **权限对齐**：宿主目录 UID/GID 必须是 `1000:1000`（`HOST_UID/HOST_GID=1000`），否则容器 `dev` 用户无权写。
   ```bash
   chown -R 1000:1000 /workspace/ai-docker/solutions/devbox/data
   ```
2. **filebrowser 根参数在镜像内写死**：`-r /home/dev/data` 来自镜像 entrypoint，非本分支环境变量直接控制。要改根，优先用「挂载内容」而非「改根」（方案 A/C），或在 entrypoint 层覆盖（需改镜像/上游，超出本分支范围）。
3. **不要挂载敏感目录**：宿主 `/root`、`/etc`、`.ssh`、`*.key`、`.env`、git 凭据等**绝不可**挂进可被网页访问的 filebrowser，即便只读——分享链接持有者可浏览。
4. **公网暴露面**：filebrowser 与导航页同域、共用分享链接鉴权 + DevBox 登录态。把它当作「公网可达的文件入口」对待，**只放可公开的文件**。
5. **容器重建持久化**：只有被 `-v` 挂载的目录会持久。写进镜像内其它路径（如 `/home/dev/data` 未挂载时）会在 `docker run --rm` 重建后丢失。

## 7. 推荐落地步骤（本次采用）

> 本次按**方案 A**保持现状：`DATA_DIR` 作为唯一可写根目录，零改动、零风险。
> 若后续要浏览宿主其它目录，按**方案 B + `:ro`** 增量挂载，并在本文登记变更。

操作步骤（未来需要时）：

1. 编辑 `/workspace/ai-docker/develop/devbox/workbuddy/scripts/start-devbox.sh`，在 `docker run` 增加 `-v <宿主>:<容器>:ro`。
2. `bash -n` 语法检查。
3. 重启服务：`supervisorctl restart workbuddy-devbox`（会重建容器，注意先备份数据目录）。
4. 验证：`docker exec workbuddy-devbox ls <容器路径>` + 浏览器打开 `/file-share/` 确认可见。
5. 在 `CHANGELOG.md` 登记本次变更。

## 8. 快速命令参考

```bash
# 宿主 → 数据目录写文件
echo hi > /workspace/ai-docker/solutions/devbox/data/hello.txt

# 容器内查看数据目录
docker exec -u dev workbuddy-devbox ls -la /home/dev/data

# 修正属主
chown -R 1000:1000 /workspace/ai-docker/solutions/devbox/data

# 重启 devbox（挂载变更后）
/.PlnPyKFp4CRfFtgC1/bin/supervisord ctl -c /.PlnPyKFp4CRfFtgC1/supervisord-conf/supervisord.conf restart workbuddy-devbox

# 浏览器入口
https://a6bd1092e395a48f7.apps.workbuddy.host/file-share/
```
