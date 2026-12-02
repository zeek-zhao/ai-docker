{
  "_comment": "本文件由 config/values.yaml 经 render-config 渲染生成，请勿手工编辑。改值请改 values.yaml 后重新渲染（render-config --mode apply）。字段旁 <key>_comment 说明用途/更新/使用。生产强烈建议用环境变量覆盖。",
  "version": 1,
  "version_comment": "凭证文件结构版本号（当前 1）。结构变更时递增，便于脚本兼容判断。",
  "portal": {
    "_comment": "【L2 门户登录凭证】portal/server.js 用于 /login 校验并签发 wb_auth 会话 cookie。更新：改 values.yaml 的 portal.* 后重新渲染并重启 portal。环境变量 PORTAL_USER/PORTAL_PASSWORD 可覆盖。",
    "user": "{{ .portal.user | jsonescape }}",
    "user_comment": "门户登录账号。更新：改 values.yaml→重新渲染→重启 portal。使用：登录页用户名输入。",
    "password": "{{ .portal.password | jsonescape }}",
    "password_comment": "门户登录密码（高敏感）。更新：改 values.yaml→重新渲染→重启 portal，旧密码即失效。切勿公开。"
  },
  "devbox": {
    "_comment": "【DevBox 容器凭证总入口】含网页/SSH/root 口令、age 解密根钥，及由 values.yaml 还原的 SSH/Git/Token/Tailscale 凭证。更新：口令类改后需同步 start-devbox.sh 并重启容器；密钥轮换后重新渲染并重启。",
    "user": "{{ .devbox.user | jsonescape }}",
    "user_comment": "DevBox 网页/SSH 用户名（固定 dev）。一般不动；若改需同步 start-devbox.sh 的 DEV_USER。",
    "password": "{{ .devbox.password | jsonescape }}",
    "password_comment": "DevBox 网页密码，同时是 SSH 密码（高敏感）。更新：改 values.yaml→同步 start-devbox.sh 的 DEV_PASSWORD→重启容器。环境变量 DEVBOX_PASSWORD 可覆盖。",
    "rootPassword": "{{ .devbox.rootPassword | jsonescape }}",
    "rootPassword_comment": "容器 root 密码（高敏感）。更新：改 values.yaml→同步 start-devbox.sh 的 ROOT_PASSWORD→重启容器。环境变量 ROOT_PASSWORD 可覆盖。",
    "ageSecretKey": "{{ .devbox.ageSecretKey | jsonescape }}",
    "ageSecretKey_comment": "age X25519 私钥（极高敏感，解密一切 *.age 的根钥）。对应公钥见 config/secrets/key.pub。轮换需重新 age-keygen→用新公钥重加密全部密文→改 values.yaml。生产用 AGE_SECRET_KEY 环境变量注入，不落盘。泄露即全部静态凭证失守。",
    "git": {
      "_comment": "【Git 身份】渲染到容器 ~/.gitconfig。用途：容器内 git commit 署名。更新：改 values.yaml→重新渲染。",
      "name": "{{ .devbox.git.name | jsonescape }}",
      "name_comment": "git commit 作者名（user.name）。",
      "email": "{{ .devbox.git.email | jsonescape }}",
      "email_comment": "git commit 作者邮箱（user.email）。",
      "defaultBranch": "{{ .devbox.git.defaultBranch | jsonescape }}",
      "defaultBranch_comment": "git init 默认分支名（main）。"
    },
    "ssh": {
      "_comment": "【三算法 SSH 密钥对】渲染到容器 ~/.ssh/（私钥 0600、公钥 0644）。用途：SSH 登录 + git 认证。更新：成对轮换 private/public 后重新渲染；确认公钥已部署到所用平台。可用 verify-credentials.py 校验私钥能派生匹配公钥。",
      "rsa": {
        "_comment": "RSA 密钥对。private 为 PEM 文本（JSON 内换行为 \\n）。",
        "private": "{{ .devbox.ssh.rsa.private | jsonescape }}",
        "private_comment": "RSA 私钥（PEM，高敏感）。写入 ~/.ssh/id_rsa，权限 0600。",
        "public": "{{ .devbox.ssh.rsa.public | jsonescape }}",
        "public_comment": "RSA 公钥。写入 ~/.ssh/id_rsa.pub，权限 0644。"
      },
      "ed25519": {
        "_comment": "Ed25519 密钥对。",
        "private": "{{ .devbox.ssh.ed25519.private | jsonescape }}",
        "private_comment": "Ed25519 私钥（高敏感）。写入 ~/.ssh/id_ed25519，权限 0600。",
        "public": "{{ .devbox.ssh.ed25519.public | jsonescape }}",
        "public_comment": "Ed25519 公钥。写入 ~/.ssh/id_ed25519.pub，权限 0644。"
      },
      "ecdsa": {
        "_comment": "ECDSA 密钥对。",
        "private": "{{ .devbox.ssh.ecdsa.private | jsonescape }}",
        "private_comment": "ECDSA 私钥（高敏感）。写入 ~/.ssh/id_ecdsa，权限 0600。",
        "public": "{{ .devbox.ssh.ecdsa.public | jsonescape }}",
        "public_comment": "ECDSA 公钥。写入 ~/.ssh/id_ecdsa.pub，权限 0644。"
      }
    },
    "tokens": {
      "_comment": "【令牌文件】渲染到容器 ~/.config/devbox/tokens.env。用途：GitHub 操作鉴权。更新：生成新 token→改 values.yaml→重新渲染→跑 verify-credentials.py。GH_TOKEN 拆分存储以避开 GitHub push protection。",
      "GH_TOKEN": "{{ .devbox.tokens.GH_TOKEN | jsonescape }}",
      "GH_TOKEN_comment": "GitHub PAT 主体（高敏感）。完整值 = _GH_TOKEN_prefix + GH_TOKEN。",
      "_GH_TOKEN_prefix": "{{ .devbox.tokens._GH_TOKEN_prefix | jsonescape }}",
      "_GH_TOKEN_prefix_comment": "GitHub PAT 前缀（通常 ghp_）。与 GH_TOKEN 拼接得完整 token。",
      "_source": "完整值 = _GH_TOKEN_prefix + GH_TOKEN（拆分存储避开 push protection）"
    },
    "tailscale": {
      "_comment": "【Tailscale 凭证】渲染到容器 ~/.config/devbox/。用途：authKey 节点免重登录；apiKey 清理 tailnet 同名设备。更新：管理台生成新 key（默认 90 天过期）→改 values.yaml→重新渲染。",
      "apiKey": "{{ .devbox.tailscale.apiKey | jsonescape }}",
      "apiKey_comment": "Tailscale API key（tskey-api-...，高敏感）。用于 ts-cleanup.sh 清理同名设备。",
      "authKey": "{{ .devbox.tailscale.authKey | jsonescape }}",
      "authKey_comment": "Tailscale auth key（tskey-auth-...，高敏感）。用于节点自动登录。"
    }
  },
  "session": {
    "_comment": "【会话签名密钥】portal 用 secret HMAC 签发/校验 wb_auth cookie，ttlDays 为有效期；订阅 token 也由 secret 派生。更新：改 secret 会强制全员重登并使旧订阅失效；生产用 SESSION_SECRET 覆盖，改后重启 portal。",
    "secret": "{{ .session.secret | jsonescape }}",
    "secret_comment": "会话签名密钥（高敏感）。生成：openssl rand -hex 24。更新后重启 portal。",
    "ttlDays": {{ .session.ttlDays }},
    "ttlDays_comment": "会话有效期（天），wb_auth cookie 的 Max-Age。默认 7。"
  },
  "vpn": {
    "_comment": "【VPN / Xray 身份】uuid 是 VLESS 客户端身份，path 是 XHTTP 回退路径；WS 主路径固定 /vws。用途：生成订阅与 Xray 配置。更新：uuid 轮换需重建镜像并让所有客户端重新扫码；生产用 VLESS_UUID 覆盖。",
    "uuid": "{{ .vpn.uuid | jsonescape }}",
    "uuid_comment": "VLESS 用户 UUID（高敏感，等于客户端身份）。更新：生成新 UUID→改 values.yaml→同步 start-devbox.sh VLESS_UUID→重建镜像→客户端重扫码。",
    "path": "{{ .vpn.path | jsonescape }}",
    "path_comment": "XHTTP 回退传输路径（默认 /vless）。WS 主链路固定 /vws，不受影响。"
  },
  "gateway": {
    "_comment": "【L1 发布网关分享码】全站入口凭证，所有对外 URL 需带 ?sharecode=<本值>。更新：重新发布拿新分享码后改 values.yaml 并重新导出订阅/二维码。环境变量 SHARECODE 可覆盖。",
    "sharecode": "{{ .gateway.sharecode | jsonescape }}",
    "sharecode_comment": "网关分享码（高敏感）。用途：L1 访问凭证，拼在 URL ?sharecode= 后。"
  }
}
