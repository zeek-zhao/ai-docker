# magpie-gw-deploy-kit —— 交互式一键部署套件

一键在任意装了 docker 的宿主机上部署 magpie-gw（tailscale + magpie + caddy 三服务）。

## 使用（宿主机）
```bash
docker run -it --rm -e HOST_WORK=<宿主目标目录绝对路径> \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v <目标目录>:/work \
  ghcr.io/zeek-zhao/magpie-gw-deploy-kit:<tag>
```
镜像内自动执行 installer/install.sh：
1. **动态交互配置**：TS authkey、web_key、三把网关 Key（deploy/usage/dev，回车自动生成）、LAN IP、TS 节点名、镜像 tag、代理；
2. **生成配置**：目标目录写出 `deploy-state.yaml`（真实）+ `deploy-state.yaml.example`（样例，占位符化）；
3. **启动服务**：compose 拉起 → 回填 TS IPv4 → 打印访问地址。

产物目录即完整部署目录（deploy.sh、deploy/、docker-compose.yml、caddy/）。
