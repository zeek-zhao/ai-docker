#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""devbox-ssh 唯一配置源生成器（kit 安装器接线，v27.1 W5/W6）。

由 common/deploy/installer-lib.sh ins_render_solution_config 在派生完成后调用：
安装器容器自身以 root 身份直接 python3 执行（不经 docker run 镜像跑 v21/init——
该路径曾以错误身份执行 mkdir /run/devbox 失败；容器内本进程天然 root，无身份问题）。

读取安装器派生环境变量：
  DEPLOY_CONFIG_FILE      输出路径（必配：deploy ins_render_solution_config 传入；
                          缺省回落 $DEPLOY_DIR/devbox-ssh/config.yaml）
  DEPLOY_WEB_PORT         对外页面端口（问卷 WEB_PORT 同源；默认 8443）
  DEPLOY_ADMIN_PASSWORD           管理员（dev 用户）密码（问卷问项接线，W6）；空则随机生成
  DEPLOY_CONTAINER_NAME   容器/项目名 → identity.name（默认 devbox-ssh）
  CONFIG_REPO             备份仓（可选，透传 backup.repo）

输出与 solutions/devbox-ssh/tools/v21/init 非交互形态完全同构的唯一配置源
config.yaml（0600）：容器内 04-config.sh 加载 → render-config 渲染落位；
network.web_port 即 Caddy 实际监听端口（W7 端口语义由此贯通）。
"""
import os
import secrets
import string
import sys
import uuid


def _gen_pw(n: int = 20) -> str:
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(n))


def _q(v) -> str:
    """YAML 双引号字符串转义（反斜杠/双引号）。"""
    return str(v).replace("\\", "\\\\").replace('"', '\\"')


def main() -> int:
    out = os.environ.get("DEPLOY_CONFIG_FILE") or os.path.join(
        os.environ.get("DEPLOY_DIR", "/tmp"), "devbox-ssh", "config.yaml")
    web_port = (os.environ.get("DEPLOY_WEB_PORT") or "").strip() or "8443"
    if not web_port.isdigit():
        print("[gen-config] DEPLOY_WEB_PORT 非数字（%r），回退 8443" % web_port, flush=True)
        web_port = "8443"
    dev_pw = (os.environ.get("DEPLOY_ADMIN_PASSWORD") or "").strip() or _gen_pw()
    root_pw = _gen_pw()
    name = (os.environ.get("DEPLOY_CONTAINER_NAME") or "").strip() or "devbox-ssh"
    vpn_uuid = str(uuid.uuid4())
    config_repo = os.environ.get("CONFIG_REPO", "")

    parent = os.path.dirname(out)
    if parent:
        os.makedirs(parent, exist_ok=True)
    body = f'''# =============================================================================
# devbox-ssh v27.1 唯一配置源（kit 安装器 gen-config.py 以容器 root 身份生成）
# 之后一切启动只读本文件：容器内 04-config.sh 加载、render-config 渲染落位；
# 变更请用 config-push 同步备份仓（含一致性哈希比对）。
# =============================================================================
identity:
  name: "{_q(name)}"
network:
  web_port: {web_port}
  ssh_bind: ""
  hosts: []
  tls: {{ mode: self-signed }}
auth:
  users:
    - name: dev
      password: "{_q(dev_pw)}"
    - name: root
      password: "{_q(root_pw)}"
services:
  filebrowser: true
  homepage: true
  terminal: true
  portal_auth: true
  vpn:
    enabled: true
    uuid: "{vpn_uuid}"
    sharecode: ""
backup:
  repo: "{_q(config_repo)}"
  branch: "main"
  path: ""
'''
    with open(out, "w", encoding="utf-8") as fh:
        fh.write(body)
    os.chmod(out, 0o600)
    print("[gen-config] devbox-ssh 配置源已生成: %s（%d bytes，0600）" % (out, os.path.getsize(out)), flush=True)
    print("[gen-config] 管理员密码已写入 auth.users[dev]（问卷 DEPLOY_ADMIN_PASSWORD 接线，W6）", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
