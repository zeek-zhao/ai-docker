# magpie-gw 平滑升级方案（2026-12-10 批示⑤）

> **⚠ 失效边界标注（T-19/E-4，2026-12-15）**：本文上半部（§1/§2）所述「gh 叠加镜像
> `magpie-gw-magpie-gh:local` 基于镜像叠加 gh+git」为**旧 gw 一体镜像口径，已下线失效**；
> 现行形态 = magpie 独立镜像 + 独立网关（gh 能力归 magpie 容器内置 glue 入口），
> 升级链路中「gh 叠加镜像需重建」一项不再适用。其余升级三不原则与容器影响评估仍有效。

> 背景：上游 magpie 约**每天发布一次**新版本。本方案定义「稳定版每日拉取 → 版本号镜像 → 本地平滑升级」的完整链路，升级过程不影响正在运行的服务。

## 1. 镜像发布链（GitHub CI 自动）

```
上游 release（每日）→ mirror-sync.yml 定时抓「最新稳定版」
  → 推送三个 tag 到 ghcr.io/<owner>/magpie：
      <版本号>            （如 v1.2.3，不可变）
      <版本号>-<日期>     （如 v1.2.3-20261210，双保险）
      stable              （始终指向最新稳定版）
  → prune job 仅保留最近 3 个版本化 tag（latest 语义由 stable 承担）
```

- `latest` tag **不使用**（语义模糊）；`stable` 即「最新稳定版」事实 latest。
- 版本号 tag 不可变，保证回滚可复现。

## 2. 本地 docker 升级影响评估

| 项 | 影响 | 说明 |
|---|---|---|
| magpie 容器重建 | **短暂中断（秒级）** | `docker compose up -d magpie` 只重建变更服务；TS/Caddy 不动 |
| 数据卷 | 无影响 | `magpie-gw-data`（state/插件/caller-keys）与 `magpie-gw-config` 持久化，重建保留 |
| TS 身份 | 无影响 | `magpie-gw-ts-state` 独立卷，节点名/IP 不变 |
| Caddy 证书 | 无影响 | `caddy-data` 卷持久，浏览器信任不失效 |
| gh 叠加镜像 | ~~需重建~~ **已下线** | 旧 gw 一体镜像叠加口径已失效（见头部标注）；现行 magpie 独立镜像升级无此步骤 |
| 网关 Key | 无影响 | state 为事实源，seed 幂等 |

**结论：升级只重启 magpie 一个容器，TS 网络栈与 Caddy 入口不重建，中断 ≈ 容器重启时间（<10s）；非升级窗口服务完全不受影响。**

## 3. 平滑升级操作（deploy 目录内）

```bash
# 1) 拉新稳定版镜像（CI 已推 <ver> 与 stable）
docker pull ghcr.io/<owner>/magpie:stable
# 2) 重建 gh 叠加镜像（deploy-up.sh 自动完成：inspect 不存在则 build）
rm -f 无需；直接删旧的：
docker image rm magpie-gw-magpie-gh:local 2>/dev/null || true
# 3) 滚动重建（deploy-up.sh 幂等 seed：service.lock 清理 + 网关 Key 重种）
./deploy/deploy-up.sh up -d
# 4) 验证
./tools/runtime/test-models.sh            # 模型探测
./tools/runtime/test-mcp.sh               # MCP 端点
curl -sk -o /dev/null -w '%{http_code}\n' https://<TS_IP>/v1/models \
  -H "Authorization: Bearer <gateway_key_usage>"   # 期望 200
```

## 4. 回滚

```bash
# state images.magpie_image 改回旧版本号 tag，然后：
docker image rm magpie-gw-magpie-gh:local
./deploy/deploy-up.sh up -d
```

版本号 tag 保留最近 3 个，可回滚到任一历史稳定版。

## 5. 完全无人值守（可选进阶）

在宿主 crontab（或 CI runner 同机任务）：

```
17 4 * * * cd /home/<user>/magpie-gw-deploy && docker pull ghcr.io/<owner>/magpie:stable \
  && docker image rm magpie-gw-magpie-gh:local 2>/dev/null; ./deploy/deploy-up.sh up -d >> /tmp/magpie-upgrade.log 2>&1
```

- 凌晨低峰执行；升级失败时旧容器仍在跑（`up -d` 拉起失败不会停旧服务，除非镜像缺失）。
- 升级前后由 test-models.sh 退出码判断健康，异常时告警（可接 webhook）。


## magpie 升级的数据持久化（v20-P3 · 备份优化方案五）

magpie 镜像升级（`docker pull ghcr.io/zeek-zhao/magpie:stable && compose up -d --force-recreate magpie`）时数据持久化由以下机制保障：

1. **数据全部落在 /data**：自研镜像入口 `docker-entrypoint.sh` 强制 `HOME="$MAGPIE_HOME"`（默认 /data）——state、插件（plugins.yml 注册表）、caller-keys、供应商配置全部随 `magpie-gw-data:/data` 命名卷保留（v14 教训：官方镜像 HOME=/config/home 匿名卷会随重建丢弃，已规避）。
2. **挂载点权限烘焙**：镜像 final 段 `mkdir -p /data && chown 1000:1000 /data`——命名卷首次创建时属主即正确（2026-12-10 214 实锤：无此层时卷默认 root 属主 → 容器内 mkdir /data/plugins 被拒循环重启；deploy-up.sh 另有首启前卷属主修复兜底）。
3. **升级三不原则**：不删除 magpie-gw-data / magpie-gw-config 卷；`up -d --force-recreate magpie` 只重建容器；插件种子升级为幂等补装（已注册的跳过，用户数据不被覆盖）。
4. **升级前快照**：tools/ops/make-backup.sh 生成配置快照（config-from-backup.yaml）推备份仓——升级失败可回滚镜像 tag + 快照恢复。
5. **回滚路径**：`MAGPIE_RUNTIME_IMAGE=ghcr.io/zeek-zhao/magpie:<旧 tag>` 写 .env → compose up -d --force-recreate magpie。
