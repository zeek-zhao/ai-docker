'use strict';
// =============================================================================
// wb-portal —— WorkBuddy 公网门户：统一鉴权 + 导航页 + 反代 DevBox + 容器监控 + VPN 订阅
// 分支：deploy/workbuddy
// 职责：
//   - 监听 $PORT（发布平台注入），0.0.0.0 绑定
//   - 统一登录：/login 校验凭证（credentials.json）→ 签发 HMAC 会话 cookie（wb_auth）
//     并对 / /vpn /monitor 及所有反代服务做登录守卫；未登录跳 /login?next=
//   - 登录成功后后端静默调用 DevBox auth-gate 换取 devbox_auth cookie 一并下发，
//     实现"一次登录，导航页 + 全部 DevBox 服务通用"（用户无需二次登录）
//   - / → 导航页；/monitor → 容器监控；/vpn → VPN 说明 + 订阅二维码
//   - /vpn/sub/* → Clash Meta / vless 订阅（全局代理 + 局部代理）
//   - 其余路径 → 透传反代到 DevBox 网关 127.0.0.1:8080，支持 WebSocket
// 说明：最外层 WorkBuddy 发布网关的 sharecode 鉴权（__wb_rsc）与本层登录叠加；
//       /vless/* 为 VPN 协议路径，不做本层会话守卫（客户端用 UUID + sharecode）。
// 变更记录：见同目录 CHANGELOG.md（每次变动均登记）
// =============================================================================

const http = require('http');
const https = require('https');
const net = require('net');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
// P1-6：同步 execFileSync 改异步 execFile（promisify），避免阻塞事件循环。
const { execFile } = require('child_process');
const { promisify } = require('util');
const execFileAsync = promisify(execFile);
const { rewriteLocation } = require('./lib/location-rewrite');
// P1-7：核心纯逻辑抽到 lib/portal-core.js，server 与单测共用同一份实现。
// R35：upstreamProtocol 按端口解析反代协议——Caddy:8080 在 ENABLE_TLS=1（默认）用 https，VPN WS:10001 恒 http。
const { createPortalCore, createLoginLimiter, upstreamProtocol } = require('./lib/portal-core');
// W4：订阅三格式公共模块（与 vpn-sub.sh 共用），默认 host=PUBLIC_HOST port=443 tls=true
const { buildVless, buildClash, buildSingbox } = require('./lib/subscription');

const PORT = Number(process.env.PORT || 3000);
const UPSTREAM = { host: '127.0.0.1', port: 8080 };
// R35：Caddy 网关是否已启用自签 TLS。与镜像 entrypoint.d/10-base.sh 的 ENABLE_TLS（默认 1）对齐。
// 部署侧可用 UPSTREAM_TLS=0 显式覆盖（仅当 DevBox 网关确实以 http 运行时）。
const UPSTREAM_TLS = String(process.env.UPSTREAM_TLS ?? process.env.ENABLE_TLS ?? '1') !== '0';
// 自签证书：https 反代必须忽略证书校验，否则 401/自签链错误；仅对本地上游 127.0.0.1 生效，安全可控。
const REJECT_UNAUTHORIZED = String(process.env.UPSTREAM_TLS_REJECT_INVALID ?? '0') === '1';
const httpsAgent = new https.Agent({ rejectUnauthorized: REJECT_UNAUTHORIZED });
// 统一选择 http/https 请求模块：按目标端口决定协议（Caddy 用 https，VPN WS 用 http）。
function upstreamRequest(port, opts, cb) {
  const proto = upstreamProtocol({ port, caddyPort: UPSTREAM.port, enableTls: UPSTREAM_TLS });
  if (proto === 'https') {
    return https.request(Object.assign({}, opts, { agent: httpsAgent }), cb);
  }
  return http.request(opts, cb);
}
// F2：PUBLIC_HOST 默认不再写死他人沙箱域名；为空时启动告警并回落 127.0.0.1:${PORT}
const PUBLIC_HOST = process.env.PUBLIC_HOST || '';
const PUBLIC_ORIGIN = process.env.PUBLIC_ORIGIN || (PUBLIC_HOST ? 'https://' + PUBLIC_HOST : 'http://127.0.0.1:' + PORT);
const INDEX_FILE = path.join(__dirname, 'index.html');
const LOGIN_FILE = path.join(__dirname, 'login.html');
const MONITOR_FILE = path.join(__dirname, 'monitor.html');
const VPN_FILE = path.join(__dirname, 'vpn.html');
const CRED_FILE = path.join(__dirname, 'credentials.json');
const DEVBOX_CONTAINER = process.env.DEVBOX_CONTAINER || 'workbuddy-devbox';

// ---------------------------------------------------------------------------
// 凭证集中读取（W3-1：env → credentials.json → 交互询问/随机持久化）
//   · 删除 5 处公开默认值（门户密码/Devbox密码/默认会话密钥/UUID/分享码），不再有"人人皆知"的兜底口令。
//     旧值曾进入 Git 历史，视为泄露，详见 docs/认证与凭证管理方案.md §2.2 轮换提示。
//   · 持久化目录 /var/lib/devbox/（权限 600），重启不变；无 TTY 默认随机并汇总列出。
//   · STRICT_SECRETS=1 时缺项直接报错退出（生产强约束）。
// ---------------------------------------------------------------------------
const SECRET_PERSIST_DIR = '/var/lib/devbox';
const _randomizedSecrets = [];
function genSecret(kind) {
  switch (kind) {
    case 'secret': return crypto.randomBytes(24).toString('hex');
    case 'sharecode': return crypto.randomBytes(6).toString('base64url').toUpperCase().slice(0, 10);
    case 'uuid': return crypto.randomUUID();
    default: return crypto.randomBytes(18).toString('hex');
  }
}
function resolveSecret(name, envVal, credVal, kind, promptField) {
  if (envVal) return envVal;                       // 1) 环境变量优先
  if (credVal) return credVal;                     // 2) credentials.json
  const persistFile = path.join(SECRET_PERSIST_DIR, name);
  try {                                            // 3) 已持久化值（重启不变）
    const v = fs.readFileSync(persistFile, 'utf8').trim();
    if (v) return v;
  } catch (_) {}
  // 4) 缺配置：交互询问 [Y/n]，非交互默认随机 + 持久化
  const msg = `[!] 未检测到 ${name}。继续将随机生成并持久化到 ${SECRET_PERSIST_DIR}/，重启不变。是否继续？[Y/n] `;
  let answer = 'y';
  if (process.stdin.isTTY) {
    try {
      process.stderr.write(msg);
      const buf = Buffer.alloc(64);
      const n = fs.readSync(0, buf, 0, buf.length, null);
      answer = (buf.toString('utf8', 0, n).trim() || 'y').toLowerCase();
    } catch (_) { answer = 'y'; }
  }
  if (answer === 'n' || answer === 'no') {
    console.error(`[!] 已拒绝随机生成。请填写字段：${promptField}（或设置对应环境变量）后重启。`);
    process.exit(2);
  }
  if (process.env.STRICT_SECRETS === '1') {
    console.error(`[!] STRICT_SECRETS=1 且缺少 ${name}，拒绝随机生成。请填写 ${promptField}。`);
    process.exit(2);
  }
  const val = genSecret(kind);
  try {
    fs.mkdirSync(SECRET_PERSIST_DIR, { recursive: true, mode: 0o700 });
    fs.writeFileSync(persistFile, val, { mode: 0o600 });
  } catch (e) {
    console.error(`[!] 无法持久化 ${persistFile}（${e.message}），本次使用内存随机值，重启将变化。`);
  }
  _randomizedSecrets.push(`${name} → ${promptField}`);
  return val;
}
// S2：把「读文件」与「校验/询问」拆开——本函数只负责读 credentials.json，缺文件/坏 JSON 返回空对象。
function readCredFile() {
  try { return JSON.parse(fs.readFileSync(CRED_FILE, 'utf8')) || {}; }
  catch (_) { return {}; }
}
function loadCreds() {
  const c = readCredFile();
  return {
    portalUser: process.env.PORTAL_USER || (c.portal && c.portal.user) || 'admin',
    portalPass: resolveSecret('portal-password', process.env.PORTAL_PASSWORD, c.portal && c.portal.password, 'secret', 'credentials.json → portal.password / PORTAL_PASSWORD'),
    devUser: (c.devbox && c.devbox.user) || 'dev',
    devPass: resolveSecret('devbox-password', process.env.DEVBOX_PASSWORD, c.devbox && c.devbox.password, 'secret', 'credentials.json → devbox.password / DEVBOX_PASSWORD'),
    secret: resolveSecret('secret', process.env.SESSION_SECRET, c.session && c.session.secret, 'secret', 'credentials.json → session.secret / SESSION_SECRET'),
    ttlDays: (c.session && c.session.ttlDays) || 7,   // 会话有效期不动（"绝对不要动"约束）
    uuid: resolveSecret('vless-uuid', process.env.VLESS_UUID, c.vpn && c.vpn.uuid, 'uuid', 'credentials.json → vpn.uuid / VLESS_UUID'),
    vpath: (c.vpn && c.vpn.path) || '/vless',
    sharecode: resolveSecret('sharecode', process.env.SHARECODE, c.gateway && c.gateway.sharecode, 'sharecode', 'credentials.json → gateway.sharecode / SHARECODE'),
  };
}
const CREDS = loadCreds();
if (_randomizedSecrets.length) {
  console.warn('[wb-portal] 本次随机生成并持久化了以下凭证（请登记到 values.yaml）：');
  _randomizedSecrets.forEach(s => console.warn('  - ' + s));
}
const COOKIE_NAME = 'wb_auth';
const SESSION_MAX_AGE = CREDS.ttlDays * 24 * 3600;
// 订阅专用 token：从会话密钥派生，可由 VPN_SUB_TOKEN 覆盖。
// 客户端（Clash/v2rayN）没有浏览器会话，无法过 L2 登录守卫；订阅链接用本 token
// 作为 bearer 凭证，连同 sharecode 一起写进二维码/订阅 URL，即可免交互导入。
const SUB_TOKEN = process.env.VPN_SUB_TOKEN
  || crypto.createHmac('sha256', CREDS.secret).update('wb-vpn-sub-v1').digest('hex').slice(0, 24);

// ---------------------------------------------------------------------------
// 核心纯逻辑：由 lib/portal-core.js 提供（P1-7），此处注入真实凭证。
//   signSession/verifySession：payload = base64url(json).base64url(hmac)，防篡改、带过期
// ---------------------------------------------------------------------------
const core = createPortalCore({
  secret: CREDS.secret,
  portalUser: CREDS.portalUser,
  maxAgeSec: SESSION_MAX_AGE,
  subToken: SUB_TOKEN,
});
const {
  signSession, verifySession, parseCookies, safeEqualStr,
  validSubToken, safeNext, upstreamPath, csrfToken, csrfValid,
  escapeHtml, escapeJsStr,
} = core;
function isAuthed(req) {
  return !!verifySession(parseCookies(req.headers.cookie)[COOKIE_NAME]);
}

// 登录成功后，后端静默登录 DevBox auth-gate，拿 devbox_auth cookie 一起下发给浏览器。
// 这样用户点导航卡片进入 DevBox 服务时不再需要二次登录。
function silentDevboxLogin() {
  return new Promise((resolve) => {
    const body = new URLSearchParams({ username: CREDS.devUser, password: CREDS.devPass, next: '/' }).toString();
    const r = upstreamRequest(UPSTREAM.port, {
      hostname: UPSTREAM.host, port: UPSTREAM.port, path: '/login', method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'Content-Length': Buffer.byteLength(body) },
    }, (res) => {
      const sc = res.headers['set-cookie'] || [];
      const db = sc.find((x) => /^devbox_auth=/.test(x));
      res.resume();
      resolve(db ? db.split(';')[0] : null);
    });
    r.on('error', () => resolve(null));
    r.setTimeout(6000, () => { try { r.destroy(); } catch (_) {} resolve(null); });
    r.end(body);
  });
}
function cookieAttrs(maxAge) {
  return `Path=/; Max-Age=${maxAge}; HttpOnly; Secure; SameSite=None`;
}

// ---------------------------------------------------------------------------
// P1-1/P1-2/P1-3：登录限流 + 常量时间凭证比较 + CSRF（均为进程内、零外部依赖）
//   safeEqualStr/csrfToken/csrfValid 由 lib/portal-core.js 提供（见顶部解构）。
// ---------------------------------------------------------------------------
// P1-1 + W5：按 IP + 用户名维度的进程内失败计数与临时锁定（纯逻辑抽到 portal-core.js 便于单测）。
const LOGIN_MAX_FAILS = 5;
const LOGIN_WINDOW_MS = 5 * 60 * 1000;
const limiter = createLoginLimiter({ maxFails: LOGIN_MAX_FAILS, windowMs: LOGIN_WINDOW_MS });
const loginIsLocked = limiter.isLocked;
const loginLockedFor = limiter.lockedFor;
const loginNoteFail = limiter.noteFail;
const loginClear = limiter.clear;
// 过期记录定期清理，避免 Map 无限增长
const loginSweeper = setInterval(() => limiter.sweep(), 60 * 1000);
if (loginSweeper.unref) loginSweeper.unref();

// P1-3：CSRF token —— cookie 存随机 nonce（HttpOnly），表单存 HMAC(secret, nonce)。
// 沿用现有 HMAC 工具与 SESSION_SECRET；不引入依赖，不改 SameSite=None 跨域能力。
const CSRF_COOKIE = 'wb_csrf';
function newCsrf() {
  const nonce = crypto.randomBytes(18).toString('base64url');
  return { nonce, token: csrfToken(nonce) };
}
// csrfValid 来自 core，签名为 (cookieHeader, tokenFromForm)

// ---------------------------------------------------------------------------
// DevBox 的 DSH token / Magpie key 每次容器重启都会变化，按当前实际值注入导航页。
// ---------------------------------------------------------------------------
// N7：token 与 key 分开缓存——任一项为空不应导致每次请求都起 docker exec。
let dshTokenCache = { value: '', at: 0 };
let magpieKeyCache = { value: '', at: 0 };
// P1-6：异步子进程执行器 —— promisify(execFile)，返回 Promise<{stdout,stderr}>。
// 失败/超时由调用方 catch 后按既有降级口径处理（返回空值）。
function execFileP(args, timeout) {
  return execFileAsync('docker', args, { encoding: 'utf8', timeout: timeout || 5000 });
}
async function dockerExec(script, timeout) {
  const { stdout } = await execFileP(['exec', DEVBOX_CONTAINER, 'sh', '-c', script], timeout);
  return stdout;
}
// VPN WS 直连上游：/vws 走 Xray WS :10001。该端口未发布到宿主机，
// 但宿主机可直接访问容器 bridge IP（docker0），故动态解析容器 IP 并缓存。
// 失败时回退到 127.0.0.1（若将来改成 --publish 10001 亦兼容）。
const WS_UPSTREAM_PORT = Number(process.env.VLESS_WS_PORT || 10001);
let wsIpCache = { ip: '', at: 0 };
async function wsUpstream() {
  const now = Date.now();
  if (now - wsIpCache.at < 30000 && wsIpCache.ip) return { host: wsIpCache.ip, port: WS_UPSTREAM_PORT };
  let ip = process.env.DEVBOX_BRIDGE_IP || '';
  if (!ip) {
    try {
      const r = await execFileP(['inspect', '-f', '{{.NetworkSettings.IPAddress}}', DEVBOX_CONTAINER], 4000);
      ip = String(r.stdout || '').trim();
    } catch (_) {}
  }
  if (ip) wsIpCache = { ip, at: now };
  return { host: ip || '127.0.0.1', port: WS_UPSTREAM_PORT };
}
// N7：token/key 各自独立缓存（TTL 15s）——任一项为空不应拖累另一项反复起 docker exec。
async function dshToken() {
  const now = Date.now();
  if (dshTokenCache.value && now - dshTokenCache.at < 15000) return dshTokenCache.value;
  let token = '';
  try {
    const url = await dockerExec('cat /run/devbox/dsh/url.txt 2>/dev/null');
    const m = url.match(/token=([A-Za-z0-9._-]+)/);
    if (m) token = m[1];
  } catch (_) {}
  if (token) dshTokenCache = { value: token, at: now };
  return token;
}
// N1：Magpie key 以 /var/lib/devbox/magpie-web-key 文件为唯一事实源（权限 600，root 可读）。
// 正则仅为兜底：放宽到 key 的合法字符集 [A-Za-z0-9._~-]+，且 tail -1（SERVICES.md 末尾为最新值）。
// 旧正则 [A-Za-z0-9]+ 遇 - _ . ~ 会截断（如 workbuddy-workbuddy→workbuddy），直接导致面板要求手输 K。
async function magpieKey() {
  const now = Date.now();
  if (magpieKeyCache.value && now - magpieKeyCache.at < 15000) return magpieKeyCache.value;
  let key = '';
  try {
    const raw = await dockerExec('cat /var/lib/devbox/magpie-web-key 2>/dev/null');
    key = String(raw || '').trim();
  } catch (_) {}
  if (!key) {
    try {
      const svc = await dockerExec('grep -oE "magpie/\\?k=[A-Za-z0-9._~-]+" /run/devbox/SERVICES.md 2>/dev/null | tail -1');
      const m = svc.match(/k=([A-Za-z0-9._~-]+)/);
      if (m) key = m[1];
    } catch (_) {}
  }
  if (key) magpieKeyCache = { value: key, at: now };
  return key;
}
async function devboxTokens() {
  const [token, key] = await Promise.all([dshToken(), magpieKey()]);
  return { token, key };
}

async function renderIndex() {
  let html = fs.readFileSync(INDEX_FILE, 'utf8');
  const t = await devboxTokens();
  // W4/R2：token/key 进入 JS 单引号字符串且作为 URL 查询参数——先 encodeURIComponent（escapeJsStr 不处理 URL 编码），
  // 再按 JS 上下文转义。N1：key 含 - _ . ~ 时也必须原样进 k=，不能截断。
  html = html
    .replace(/__DSH_TOKEN__/g, escapeJsStr(encodeURIComponent(t.token)))
    .replace(/__MG_KEY__/g, escapeJsStr(encodeURIComponent(t.key)));
  return html;
}

// ---------------------------------------------------------------------------
// VPN：读取容器内 Xray 运行状态，注入说明页（UUID / path / 协议 / 运行状态）
// ---------------------------------------------------------------------------
let vpnCache = { data: null, at: 0 };
async function vpnStatus() {
  const now = Date.now();
  if (vpnCache.data && now - vpnCache.at < 10000) return vpnCache.data;
  let data = {
    enabled: false, running: false,
    protocol: 'VLESS-WS / VLESS-XHTTP',
    uuid: CREDS.uuid,
    path: CREDS.vpath, port: 10000,
  };
  try {
    const raw = await dockerExec('cat /run/devbox/xray/status.json 2>/dev/null');
    const j = JSON.parse(raw.trim());
    data = Object.assign(data, j);
  } catch (_) {}
  // 以凭证文件为准（单一事实源）
  data.uuid = CREDS.uuid;
  data.path = CREDS.vpath;
  vpnCache = { data, at: now };
  return data;
}
async function renderVpn() {
  let html = fs.readFileSync(VPN_FILE, 'utf8');
  const v = await vpnStatus();
  const running = v.enabled !== false && v.running !== false;
  // W4/R2：按占位上下文分别转义——HTML 文本用 escapeHtml，JS 单引号字符串用 escapeJsStr。
  html = html
    // HTML 文本上下文
    .replace(/__PUBLIC_HOST__/g, escapeHtml(PUBLIC_HOST))
    .replace(/__PROTOCOL__/g, escapeHtml(v.protocol || 'VLESS-XHTTP'))
    .replace(/__UUID__/g, escapeHtml(v.uuid || ''))
    .replace(/__VPATH__/g, escapeHtml(v.path || '/vless'))
    .replace(/__SHARECODE__/g, escapeHtml(CREDS.sharecode))
    .replace(/__SUB_TOKEN__/g, escapeHtml(SUB_TOKEN))
    .replace(/__STATE_TEXT__/g, escapeHtml(running ? '服务运行中' : '服务未运行'))
    // JS 单引号字符串上下文（vpn.html 用独立占位符，避免与 HTML 文本位混淆）
    .replace(/__PUBLIC_ORIGIN__/g, escapeJsStr(PUBLIC_ORIGIN))
    .replace(/__SHARECODE_JS__/g, escapeJsStr(CREDS.sharecode))
    .replace(/__SUB_TOKEN_JS__/g, escapeJsStr(SUB_TOKEN))
    // 直接注入 vless:// 真实内容（含 UUID/path/分享码，JS 字符串上下文必须转义）
    .replace(/__VLESS_URI__/g, escapeJsStr(await vlessUri()))
    .replace(/__DOT_CLASS__/g, running ? '' : 'off');
  return html;
}

// ---------------------------------------------------------------------------
// VPN 订阅生成：单一 Clash Meta 配置（全局/局部在客户端内切换）+ vless + sing-box
// 关键改动：
//   1) 单一二维码/订阅，默认 mode: rule，显式 GLOBAL / PROXY 两个策略组，用户在客户端切模式。
//   2) 传输以 WebSocket（/vws，:10001）为主——v2rayN / Clash Meta 全版本原生支持；
//      保留 XHTTP（/vless，:10000）节点作兼容回退。XHTTP 的 stream-up/down 经发布网关会超时。
//      sharecode 走 query 穿过发布网关 L1 鉴权，UUID 交 Xray 校验。
//   3) 旧路径 clash-global.yaml / clash-rule.yaml 保留为同一配置别名。
// ---------------------------------------------------------------------------
const WS_NODE = 'AI-DevBox-WS';
const XHTTP_NODE = 'AI-DevBox-XHTTP';
function wsPath() { return '/vws?sharecode=' + CREDS.sharecode; }
async function xhttpPath() { const v = await vpnStatus(); return (v.path || '/vless') + '/?sharecode=' + CREDS.sharecode; }

async function vlessUri(transport) {
  const v = await vpnStatus();
  const useWs = transport !== 'xhttp';
  const rawPath = useWs ? wsPath() : await xhttpPath();
  // W4：委托公共模块（默认 host=PUBLIC_HOST port=443 tls=true，输出逐字节一致）
  return buildVless({ host: PUBLIC_HOST, port: 443, tls: true, uuid: v.uuid, path: rawPath, sharecode: CREDS.sharecode, transport: useWs ? 'ws' : 'xhttp' });
}
async function clashYaml() {
  const v = await vpnStatus();
  const wpath = wsPath();
  const xpath = await xhttpPath();
  // W4：委托公共模块（默认 host=PUBLIC_HOST port=443 tls=true，输出逐字节一致）
  return buildClash({ host: PUBLIC_HOST, port: 443, tls: true, uuid: v.uuid, wsPath: wpath, xhttpPath: xpath, sharecode: CREDS.sharecode });
}
async function singboxJson() {
  const v = await vpnStatus();
  const wpath = wsPath();
  // W4：委托公共模块（默认 host=PUBLIC_HOST port=443 tls=true，输出逐字节一致）
  return buildSingbox({ host: PUBLIC_HOST, port: 443, tls: true, uuid: v.uuid, wsPath: wpath, sharecode: CREDS.sharecode });
}

// ---------------------------------------------------------------------------
// 容器监控：读取 docker stats（无流、单次快照）+ 容器元信息，输出 JSON。
// ---------------------------------------------------------------------------
let statsCache = { data: null, at: 0 };
function parseSize(s) {
  if (!s) return 0;
  const m = String(s).trim().match(/([\d.]+)\s*(B|KB|MB|GB|TB|KiB|MiB|GiB)/i);
  if (!m) return 0;
  const n = parseFloat(m[1]);
  const u = m[2].toLowerCase();
  const mul = { b: 1, kb: 1e3, mb: 1e6, gb: 1e9, tb: 1e12, kib: 1024, mib: 1024 ** 2, gib: 1024 ** 3 };
  return Math.round(n * (mul[u] || 1));
}
async function containerStats() {
  const now = Date.now();
  if (statsCache.data && now - statsCache.at < 2000) return statsCache.data;
  let containers = [];
  try {
    const fmt = '{{.Name}}\t{{.ID}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.NetIO}}\t{{.BlockIO}}\t{{.PIDs}}';
    const r = await execFileP(['stats', '--no-stream', '--no-trunc', '--format', fmt], 12000);
    const out = r.stdout;
    containers = out.trim().split('\n').filter(Boolean).map((line) => {
      const p = line.split('\t');
      const memParts = (p[3] || '').split('/').map((x) => x.trim());
      const netParts = (p[5] || '').split('/').map((x) => x.trim());
      const blkParts = (p[6] || '').split('/').map((x) => x.trim());
      return {
        name: (p[0] || '').replace(/^\//, ''),
        id: (p[1] || '').slice(0, 12),
        cpu: parseFloat(p[2]) || 0,
        memUsage: memParts[0] || '0B',
        memLimit: memParts[1] || '',
        memPerc: parseFloat(p[4]) || 0,
        memUsageBytes: parseSize(memParts[0]),
        netIn: netParts[0] || '0B',
        netOut: netParts[1] || '0B',
        blockIn: blkParts[0] || '0B',
        blockOut: blkParts[1] || '0B',
        pids: parseInt(p[7], 10) || 0,
      };
    });
  } catch (e) {}
  let meta = {};
  try {
    // P1-4/P1-5：不再取 {{.Ports}}（前端不用），收窄调用输出面。
    const r = await execFileP(['ps', '-a', '--format', '{{.Names}}\t{{.Status}}\t{{.Image}}'], 8000);
    const out = r.stdout;
    out.trim().split('\n').filter(Boolean).forEach((line) => {
      const p = line.split('\t');
      meta[p[0]] = { status: p[1] || '', image: p[2] || '' };
    });
  } catch (_) {}
  containers.forEach((c) => {
    const m = meta[c.name] || {};
    // P1-4：仅合并前端展示所需字段；ports（端口映射）monitor.html 未使用，不下发。
    c.status = m.status || '';
    c.image = m.image || '';
  });
  let disk = null;
  // W4/R8：df 探测路径可配置（MONITOR_DISK_PATHS，逗号分隔；默认 /workspace,/var/lib/docker），
  //   不存在的路径跳过，全部不存在则不调用 df（沙箱路径差异不报错）。
  try {
    const diskPaths = String(process.env.MONITOR_DISK_PATHS || '/workspace,/var/lib/docker')
      .split(',').map((p) => p.trim()).filter(Boolean)
      .filter((p) => { try { fs.accessSync(p); return true; } catch (_) { return false; } });
    if (diskPaths.length) {
      const r = await execFileAsync('df', ['-h', ...diskPaths], { encoding: 'utf8', timeout: 5000 });
      disk = r.stdout;
    }
  } catch (_) {}
  // P1-4：裁剪 monitor.html 未使用的明细字段（ts / uptime / ports）。
  //   id/image/blockIn/blockOut/netIn/netOut 等面板实际展示项全部保留，字段名不变。
  const data = {
    host: PUBLIC_HOST,
    containers,
    disk: disk || '',
  };
  statsCache = { data, at: now };
  return data;
}

function sendJson(res, code, obj) {
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Access-Control-Allow-Origin': PUBLIC_ORIGIN,
  });
  res.end(JSON.stringify(obj));
}
function sendText(res, code, text, ctype) {
  res.writeHead(code, { 'Content-Type': (ctype || 'text/plain') + '; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(text);
}
function redirect(res, location, extraHeaders) {
  res.writeHead(302, Object.assign({ Location: location, 'Cache-Control': 'no-store' }, extraHeaders || {}));
  res.end();
}
function readBody(req, limit) {
  return new Promise((resolve, reject) => {
    let body = ''; const max = limit || 16384;
    req.on('data', (c) => { body += c; if (body.length > max) { reject(new Error('too large')); req.destroy(); } });
    req.on('end', () => resolve(body));
    req.on('error', reject);
  });
}
// P1-7：safeNext / validSubToken / upstreamPath 已抽到 lib/portal-core.js（见顶部解构）。

// ---------------------------------------------------------------------------
// 路径改写 & 反代
// ---------------------------------------------------------------------------
// rewriteLocation 已抽到 lib/location-rewrite.js（纯函数，便于单测），见 WP-004 F1
function proxyHeaders(req) {
  // N6：对外形态由平台注入 https；本地/其他网关下尊重实际 x-forwarded-proto，缺省才回落 https。
  const fwdProto = Array.isArray(req.headers['x-forwarded-proto'])
    ? req.headers['x-forwarded-proto'][0]
    : req.headers['x-forwarded-proto'];
  return Object.assign({}, req.headers, {
    host: PUBLIC_HOST,
    'x-forwarded-host': PUBLIC_HOST,
    'x-forwarded-proto': fwdProto || 'https',
  });
}
// 2.2-3：上游可达性探测（TCP 连接 DevBox 网关），供 /healthz 断言；缓存 5s 避免频繁建连。
let upstreamProbe = { reachable: false, at: 0 };
function probeUpstream() {
  return new Promise((resolve) => {
    const now = Date.now();
    if (now - upstreamProbe.at < 5000) { resolve(upstreamProbe.reachable); return; }
    let done = false;
    const finish = (v) => { if (done) return; done = true; upstreamProbe = { reachable: v, at: now }; resolve(v); };
    try {
      const sock = net.connect({ host: UPSTREAM.host, port: UPSTREAM.port });
      sock.setTimeout(2000);
      sock.once('connect', () => { sock.destroy(); finish(true); });
      sock.once('error', () => finish(false));
      sock.once('timeout', () => { sock.destroy(); finish(false); });
    } catch (_) { finish(false); }
  });
}
function proxyRequest(req, res, pathname) {
  const u = new URL(req.url, 'http://' + PUBLIC_HOST);
  const target = upstreamPath(u.pathname, u.search);
  const opts = {
    hostname: UPSTREAM.host, port: UPSTREAM.port, method: req.method,
    path: target, headers: proxyHeaders(req),
  };
  const upstream = upstreamRequest(UPSTREAM.port, opts, (upRes) => {
    const outHeaders = Object.assign({}, upRes.headers);
    if (outHeaders.location) {
      outHeaders.location = rewriteLocation(pathname, upRes.statusCode || 0, outHeaders.location);
    }
    res.writeHead(upRes.statusCode || 502, outHeaders);
    upRes.pipe(res);
  });
  upstream.on('error', (err) => {
    if (!res.headersSent) {
      res.writeHead(502, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('DevBox 服务暂不可用：' + err.message);
    } else { res.end(); }
  });
  req.pipe(upstream);
}
async function proxyUpgrade(req, socket, head) {
  const u = new URL(req.url, 'http://' + PUBLIC_HOST);
  // VPN WS 握手：/vws（主）/vless（兼容）不做网页会话守卫，认证交给 Xray UUID + 网关 sharecode。
  // 必须放行，否则 Clash Meta/v2rayN 的 WS 升级被 403，客户端连不上。
  const isVpnWs = u.pathname === '/vws' || u.pathname.startsWith('/vws/') ||
                  u.pathname === '/vless' || u.pathname.startsWith('/vless/');
  if (!isVpnWs) {
    // 其余 WebSocket（终端/DSH 依赖）需会话守卫，未登录直接断开
    const cookies = parseCookies(req.headers.cookie);
    if (!verifySession(cookies[COOKIE_NAME])) {
      socket.write('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }
  }
  const target = upstreamPath(u.pathname, u.search);
  // /vws 直连容器 Xray WS(:10001)（经 bridge IP），其余仍走 Caddy:8080
  const isWsVpn = u.pathname === '/vws' || u.pathname.startsWith('/vws/');
  // P1-6：wsUpstream 异步解析容器 IP（TTL 30s 缓存命中时无子进程调用）
  const up = isWsVpn ? await wsUpstream() : UPSTREAM;
  // R35：up.port 决定协议——Caddy:8080 用 https（tls），VPN WS:10001 用 http（Xray 明文）。
  const upstream = upstreamRequest(up.port, {
    hostname: up.host, port: up.port, method: req.method,
    path: target, headers: proxyHeaders(req),
  });
  upstream.on('upgrade', (upRes, upSocket, upHead) => {
    let hdr = 'HTTP/1.1 ' + (upRes.statusCode || 101) + ' ' + (upRes.statusMessage || 'Switching Protocols') + '\r\n';
    for (const [k, v] of Object.entries(upRes.headers)) {
      if (Array.isArray(v)) v.forEach((x) => { hdr += k + ': ' + x + '\r\n'; });
      else hdr += k + ': ' + v + '\r\n';
    }
    hdr += '\r\n';
    socket.write(hdr);
    if (upHead && upHead.length) socket.write(upHead);
    upSocket.pipe(socket); socket.pipe(upSocket);
  });
  upstream.on('error', () => { try { socket.destroy(); } catch (_) {} });
  if (head && head.length) upstream.write(head);
  upstream.end();
}

// ---------------------------------------------------------------------------
// 主路由
// ---------------------------------------------------------------------------
// W4/R1：async 主路由统一兜底——异常返回 500，不击穿进程。
//   外层非 async 回调捕获 handleRequest 的 rejected promise（Node 不处理 async 回调返回值）。
const server = http.createServer((req, res) => {
  Promise.resolve(handleRequest(req, res)).catch((err) => {
    console.error('[wb-portal] request error:', err && err.stack ? err.stack : err);
    try {
      if (!res.headersSent) {
        res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end('服务器内部错误');
      } else { res.end(); }
    } catch (_) {}
  });
});

async function handleRequest(req, res) {
  let url;
  try { url = new URL(req.url, 'http://' + PUBLIC_HOST); }
  catch (_) { url = new URL('/', 'http://' + PUBLIC_HOST); }
  const pathname = url.pathname;

  // ---- 登录页 & 登录提交（免守卫）----
  if (pathname === '/login') {
    if (req.method === 'GET') {
      let html = fs.readFileSync(LOGIN_FILE, 'utf8');
      const next = safeNext(url.searchParams.get('next'));
      // P1-3：下发会话绑定 CSRF token（表单隐藏字段 + HttpOnly cookie）
      // 复用已有 wb_csrf nonce（仍重设 cookie 保活 TTL）：任何并发请求（新标签页/预取）
      // 重签 cookie 都不会使当前表单的 token 失效，彻底杜绝"token 与 cookie 配对错乱"。
      const existingNonce = parseCookies(req.headers.cookie)['wb_csrf'];
      const csrf = existingNonce ? { nonce: existingNonce, token: csrfToken(existingNonce) } : newCsrf();
      html = html
        .replace(/__NEXT__/g, escapeHtml(next))
        .replace(/__CSRF__/g, escapeHtml(csrf.token));
      res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store',
        'Set-Cookie': `${CSRF_COOKIE}=${csrf.nonce}; ${cookieAttrs(LOGIN_WINDOW_MS / 1000)}`,
      });
      res.end(html);
      return;
    }
    if (req.method === 'POST') {
      let fields = {};
      try { fields = Object.fromEntries(new URLSearchParams(await readBody(req))); } catch (_) {}
      const clientIp = req.socket.remoteAddress || 'unknown';
      const username = String(fields.username || '');
      const failRedirect = () => redirect(res, '/login?err=1&next=' + encodeURIComponent(safeNext(fields.next)));
      // P1-1：超阈值临时锁定。锁定与凭证错误区分展示（err=lock&wait=秒），用户可明确等待。
      if (loginIsLocked(clientIp, username)) {
        const waitSec = Math.max(1, Math.ceil(loginLockedFor(clientIp, username) / 1000));
        redirect(res, '/login?err=lock&wait=' + waitSec + '&next=' + encodeURIComponent(safeNext(fields.next)));
        return;
      }
      // P1-3：CSRF 校验失败按现有登录失败路径处理
      if (!csrfValid(req.headers.cookie, String(fields.csrf || ''))) { failRedirect(); return; }
      // P1-2：用户名与口令常量时间比较（不再用裸 ===）
      const okUser = safeEqualStr(username, CREDS.portalUser);
      const okPass = safeEqualStr(String(fields.password || ''), CREDS.portalPass);
      if (!okUser || !okPass) {
        loginNoteFail(clientIp, username);
        failRedirect();
        return;
      }
      // 成功登录：清零该维度失败计数
      loginClear(clientIp, username);
      const token = signSession(CREDS.portalUser);
      const dbCookie = await silentDevboxLogin();
      const cookies = [`${COOKIE_NAME}=${token}; ${cookieAttrs(SESSION_MAX_AGE)}`];
      if (dbCookie) cookies.push(`${dbCookie}; ${cookieAttrs(SESSION_MAX_AGE)}`);
      redirect(res, safeNext(fields.next), { 'Set-Cookie': cookies });
      return;
    }
  }
  // ---- 登出 ----
  if (pathname === '/logout') {
    redirect(res, '/login', {
      'Set-Cookie': [
        `${COOKIE_NAME}=; ${cookieAttrs(0)}`,
        `devbox_auth=; ${cookieAttrs(0)}`,
      ],
    });
    return;
  }
  // ---- 健康检查（免守卫，供探活）----
  if (pathname === '/healthz') {
    // W5-4：Tailscale 状态读 ts-hosts.cache（100.x 行=已连接）；不新增页面，读不到返回 null
    let tsInfo = null;
    try {
      const cached = fs.readFileSync('/var/lib/devbox/ts-hosts.cache', 'utf8');
      const ip = (cached.split(/\s+/).find(h => /^100\.\d+\.\d+\.\d+$/.test(h)) || null);
      tsInfo = { connected: !!ip, ip };
    } catch (_) { tsInfo = null; }
    // 2.2-3：暴露对外域名与上游可达性，便于验收脚本断言（上游探测失败不影响 healthz 200）。
    const upstreamReachable = await probeUpstream();
    sendJson(res, 200, {
      ok: true,
      ts: new Date().toISOString(),
      publicHost: PUBLIC_HOST,
      upstream: { host: UPSTREAM.host, port: UPSTREAM.port, reachable: upstreamReachable },
      tailscale: tsInfo,
    });
    return;
  }

  // ---- 静态资源（免守卫，登录页/VPN页依赖）----
  if (pathname.startsWith('/assets/')) {
    const rel = path.basename(pathname); // 仅允许单层文件名，防目录穿越
    const fp = path.join(__dirname, 'assets', rel);
    try {
      const buf = fs.readFileSync(fp);
      const ct = rel.endsWith('.js') ? 'application/javascript' : rel.endsWith('.css') ? 'text/css' : 'application/octet-stream';
      res.writeHead(200, { 'Content-Type': ct + '; charset=utf-8', 'Cache-Control': 'public, max-age=3600' });
      res.end(buf);
    } catch (_) { res.writeHead(404); res.end('not found'); }
    return;
  }

  // ---- VPN 协议路径：不做门户会话守卫（客户端用 UUID + sharecode）----
  // /vws（WS 主通道）、/vless（XHTTP 兼容）原样透传到 Xray
  if (pathname === '/vws' || pathname.startsWith('/vws/') ||
      pathname === '/vless' || pathname.startsWith('/vless/')) {
    proxyRequest(req, res, pathname);
    return;
  }

  // ---- VPN 订阅：免网页会话，凭 sub token（bearer）+ 网关 sharecode 访问 ----
  // 关键修复：Clash/v2rayN 等客户端无法完成网页登录，若订阅端点在 L2 守卫之后，
  // 客户端拿到的是 302→/login 的 HTML，导入必然失败。故改为 token 鉴权并前移到守卫之前。
  // token 随二维码/订阅链接下发（链接本身即凭证），不对匿名开放。
  if (pathname.startsWith('/vpn/sub/')) {
    if (!validSubToken(url)) {
      res.writeHead(403, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end('invalid subscription token'); return;
    }
    if (/^\/vpn\/sub\/clash(-[a-z]+)?\.ya?ml$/.test(pathname)) {
      sendText(res, 200, await clashYaml(), 'application/yaml'); return; // 统一配置，所有别名同内容
    }
    if (pathname === '/vpn/sub/vless.txt' || pathname === '/vpn/sub/vless') {
      sendText(res, 200, await vlessUri(), 'text/plain'); return; // 默认 WS
    }
    if (pathname === '/vpn/sub/vless-xhttp.txt') {
      sendText(res, 200, await vlessUri('xhttp'), 'text/plain'); return; // 兼容回退
    }
    if (pathname === '/vpn/sub/singbox.json') {
      sendText(res, 200, await singboxJson(), 'application/json'); return;
    }
    res.writeHead(404); res.end('not found'); return;
  }

  // ---- favicon 免守卫（浏览器自动请求，是 CSRF 配对被冲掉的根因，必须放行）----
  // 修复前：/favicon.ico 落入统一守卫 → 302 到 /login → 每次都重签 wb_csrf cookie，
  //   把与已渲染表单 token 配对的 nonce 覆盖掉 → 浏览器提交时 HMAC 校验必然失败
  //   （凭证正确也报"账号或密码错误"；curl 等不请求图标故从未暴露）。
  // 改为：直接返回内嵌图标，不重定向、不 Set-Cookie，保持 CSRF cookie 与表单配对稳定。
  if (pathname === '/favicon.ico' || pathname === '/favicon.png' || pathname === '/apple-touch-icon.png') {
    const FAVICON_SVG = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect x="3" y="11" width="18" height="11" rx="2" fill="none" stroke="#5b8cff" stroke-width="1.8"/><path d="M7 11V7a5 5 0 0 1 10 0v4" fill="none" stroke="#5b8cff" stroke-width="1.8"/><circle cx="12" cy="16.5" r="1.3" fill="#5b8cff"/></svg>';
    res.writeHead(200, { 'Content-Type': 'image/svg+xml', 'Cache-Control': 'public, max-age=86400' });
    res.end(FAVICON_SVG);
    return;
  }

  // ---- 统一登录守卫：其余所有路径需会话 ----
  if (!isAuthed(req)) {
    // P3（v9）：sharecode 换票兜底——带合法 sharecode 的直达请求直接签发会话，
    // 不再一律 302 /login（HomePage A 类链接已拼 ?sharecode=，外层 L1 网关未带
    // cookie 时由本层兜底，直达体验不因 cookie 缺失被打断）。
    // 安全面与现状一致：sharecode 本身即是 L1 凭证，能过网关的人本来就等价于已授权；
    // 校验走常量时间比较，换票后剥离 query 中的 sharecode（避免凭证滞留地址栏/历史/日志）。
    const sc = url.searchParams.get('sharecode') || '';
    if (sc && safeEqualStr(sc, CREDS.sharecode)) {
      const token = signSession(CREDS.portalUser);
      const dbCookie = await silentDevboxLogin();
      const cookies = [`${COOKIE_NAME}=${token}; ${cookieAttrs(SESSION_MAX_AGE)}`];
      if (dbCookie) cookies.push(`${dbCookie}; ${cookieAttrs(SESSION_MAX_AGE)}`);
      url.searchParams.delete('sharecode');
      redirect(res, url.pathname + (url.search || ''), { 'Set-Cookie': cookies });
      return;
    }
    const full = pathname + (url.search || '');
    redirect(res, '/login?next=' + encodeURIComponent(full));
    return;
  }

  // ---- N1 路由级兜底：任何入口（卡片/书签/旧链接/地址栏）进 /magpie 或 /dsh 且缺鉴权参数时，
  //      先取当前 key/token 再 302 到带参地址，保证"直接点击就能进"、绝不弹输入框。
  // 注意：必须先确认没有 magpie 换票 cookie（magpie_web_<port>），否则 ?k= 换票 303→/magpie/（无 k）会
  // 被本兜底再次补 k，形成无限重定向循环。有 cookie 说明已完成换票，直接放行由 Caddy/Magpie 处理。
  const magpieCookies = Object.keys(parseCookies(req.headers.cookie)).filter((n) => /^magpie_web_\d+$/.test(n));
  if ((pathname === '/magpie' || pathname === '/magpie/') && !url.searchParams.get('k') && !magpieCookies.length) {
    const k = await magpieKey();
    if (k) { redirect(res, '/magpie/?k=' + encodeURIComponent(k)); return; }
  }
  // 同理：DSH 用 ?token= 换票后设置 dsh-auth-* cookie 并 303 Location:./（即 /dsh/ 无 token），
  // 若此处再补 token 会无限循环；已有 dsh-auth-* cookie 则放行。
  const dshAuthed = Object.keys(parseCookies(req.headers.cookie)).some((n) => n.startsWith('dsh-auth-'));
  if ((pathname === '/dsh' || pathname === '/dsh/') && !url.searchParams.get('token') && !dshAuthed) {
    const t = await dshToken();
    if (t) { redirect(res, '/dsh/?token=' + encodeURIComponent(t)); return; }
  }

  // ---- 导航页 ----
  if (pathname === '/' || pathname === '/index.html') {
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' });
    res.end(await renderIndex()); return;
  }

  // ---- 容器监控页 + API ----
  if (pathname === '/monitor' || pathname === '/monitor/' || pathname === '/monitor/index.html') {
    // C7：模板无 __PUBLIC_ORIGIN__ 占位，删除该空转替换（原文照读返回）
    const html = fs.readFileSync(MONITOR_FILE, 'utf8');
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' });
    res.end(html); return;
  }
  if (pathname === '/monitor/api/stats') { sendJson(res, 200, await containerStats()); return; }
  if (pathname === '/monitor/api/health') { sendJson(res, 200, { ok: true, ts: new Date().toISOString() }); return; }

  // ---- VPN 说明页 ----
  if (pathname === '/vpn' || pathname === '/vpn/' || pathname === '/vpn/index.html') {
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' });
    res.end(await renderVpn()); return;
  }
  if (pathname === '/vpn/api/status') { sendJson(res, 200, await vpnStatus()); return; }

  // ---- 其余：透传到 DevBox 网关 ----
  proxyRequest(req, res, pathname);
}

// P1-6：proxyUpgrade 已 async；捕获异常避免 unhandled rejection 击穿进程
server.on('upgrade', (req, socket, head) => {
  Promise.resolve(proxyUpgrade(req, socket, head)).catch(() => {
    try { socket.destroy(); } catch (_) {}
  });
});

// 2.2-2：REQUIRE_PUBLIC_HOST=1 时 PUBLIC_HOST 缺失直接拒绝启动（exit 1），不再静默回落 localhost。
if (process.env.REQUIRE_PUBLIC_HOST === '1' && !PUBLIC_HOST) {
  console.error('[wb-portal] REQUIRE_PUBLIC_HOST=1 但 PUBLIC_HOST 为空，拒绝启动。请设置对外域名。');
  process.exit(1);
}
server.listen(PORT, '0.0.0.0', () => {
  console.log(`[wb-portal] listening on 0.0.0.0:${PORT}, upstream ${UPSTREAM.host}:${UPSTREAM.port} (${UPSTREAM_TLS ? 'https' : 'http'}), auth=on`);
  // F2：PUBLIC_HOST 未配置时告警（公网订阅/分享链接需显式注入 PUBLIC_HOST）
  if (!PUBLIC_HOST) console.warn(`[wb-portal] 警告：PUBLIC_HOST 未配置，对外链接按 http://127.0.0.1:${PORT} 组装；公网部署请设置 PUBLIC_HOST。`);
});

// W4/R3：优雅退出——收到 SIGTERM/SIGINT 停止接收新连接、排空在途连接后退出。
let shuttingDown = false;
function gracefulShutdown(sig) {
  if (shuttingDown) return;
  shuttingDown = true;
  console.log(`[wb-portal] ${sig} received, shutting down gracefully...`);
  try { clearInterval(loginSweeper); } catch (_) {}
  server.close(() => {
    console.log('[wb-portal] all connections drained, exit 0');
    process.exit(0);
  });
  // 主动断开空闲 keep-alive 连接；Node 18.2+ 支持。
  if (typeof server.closeIdleConnections === 'function') server.closeIdleConnections();
  if (typeof server.closeAllConnections === 'function') server.closeAllConnections();
  // 兜底：若 10s 内未排空（如长连接 WS），强制退出，避免挂死。
  const force = setTimeout(() => { console.log('[wb-portal] drain timeout, force exit'); process.exit(0); }, 10000);
  force.unref();
}
process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));
process.on('SIGINT', () => gracefulShutdown('SIGINT'));
