'use strict';
// =============================================================================
// wb-portal —— WorkBuddy 公网门户：导航页 + 反向代理 AI DevBox + 容器监控
// 分支：deploy/workbuddy
// 职责：
//   - 监听 $PORT（发布平台注入），0.0.0.0 绑定
//   - / 与 /index.html → 返回导航页（含全部 DevBox 服务卡片）
//   - /monitor → 容器监控页；/monitor/api/stats → docker stats 实时数据
//   - /devbox-home → 反代到 DevBox 首页（/）
//   - 其余所有路径 → 透传反代到 DevBox 网关 127.0.0.1:8080
//   - 支持 WebSocket 升级（ttyd Web 终端、DSH 依赖）
//   - 透传 Set-Cookie / Location（DevBox 用相对路径，天然同域可用）
// 说明：发布网关已对整域做 sharecode 鉴权（__wb_rsc cookie，Path=/），
//       故所有子路径自动复用同一鉴权，无需逐卡片携带 sharecode。
// 变更记录：见同目录 CHANGELOG.md（每次变动均登记）
// =============================================================================

const http = require('http');
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const PORT = Number(process.env.PORT || 3000);
const UPSTREAM = { host: '127.0.0.1', port: 8080 };
const PUBLIC_HOST = process.env.PUBLIC_HOST || 'a6bd1092e395a48f7.apps.workbuddy.host';
const PUBLIC_ORIGIN = process.env.PUBLIC_ORIGIN || 'https://' + PUBLIC_HOST;
const INDEX_FILE = path.join(__dirname, 'index.html');
const MONITOR_FILE = path.join(__dirname, 'monitor.html');
const VPN_FILE = path.join(__dirname, 'vpn.html');
const DEVBOX_CONTAINER = process.env.DEVBOX_CONTAINER || 'workbuddy-devbox';

// ---------------------------------------------------------------------------
// DevBox 的 DSH token / Magpie key 每次容器重启都会变化，按当前实际值注入导航页。
// ---------------------------------------------------------------------------
let tokenCache = { token: '', key: '', at: 0 };
function dockerExec(script, timeout) {
  return execFileSync('docker', ['exec', DEVBOX_CONTAINER, 'sh', '-c', script], {
    encoding: 'utf8', timeout: timeout || 5000,
  });
}
function devboxTokens() {
  const now = Date.now();
  if (now - tokenCache.at < 15000 && tokenCache.token && tokenCache.key) return tokenCache;
  let token = '', key = '';
  try {
    const url = dockerExec('cat /run/devbox/dsh/url.txt 2>/dev/null');
    const m = url.match(/token=([A-Za-z0-9._-]+)/);
    if (m) token = m[1];
  } catch (_) {}
  try {
    const svc = dockerExec('grep -oE "magpie/\\?k=[A-Za-z0-9]+" /run/devbox/SERVICES.md 2>/dev/null | head -1');
    const m = svc.match(/k=([A-Za-z0-9]+)/);
    if (m) key = m[1];
  } catch (_) {}
  if (token && key) tokenCache = { token, key, at: now };
  return tokenCache;
}

function renderIndex() {
  let html = fs.readFileSync(INDEX_FILE, 'utf8');
  const t = devboxTokens();
  html = html.replace(/__DSH_TOKEN__/g, t.token).replace(/__MG_KEY__/g, t.key);
  return html;
}

// ---------------------------------------------------------------------------
// VPN：读取容器内 Xray 运行状态，注入说明页（UUID / path / 协议 / 运行状态）
// ---------------------------------------------------------------------------
let vpnCache = { data: null, at: 0 };
function vpnStatus() {
  const now = Date.now();
  if (vpnCache.data && now - vpnCache.at < 10000) return vpnCache.data;
  let data = {
    enabled: false, running: false,
    protocol: 'VLESS-XHTTP',
    uuid: '447097c3-f570-4477-a5d9-04a9e2efc1fe',
    path: '/vless', port: 10000,
  };
  try {
    const raw = dockerExec('cat /run/devbox/xray/status.json 2>/dev/null');
    const j = JSON.parse(raw.trim());
    data = Object.assign(data, j);
  } catch (_) {}
  vpnCache = { data, at: now };
  return data;
}
function renderVpn() {
  let html = fs.readFileSync(VPN_FILE, 'utf8');
  const v = vpnStatus();
  const running = v.enabled !== false && v.running !== false;
  html = html
    .replace(/__PUBLIC_HOST__/g, PUBLIC_HOST)
    .replace(/__PROTOCOL__/g, v.protocol || 'VLESS-XHTTP')
    .replace(/__UUID__/g, v.uuid || '')
    .replace(/__VPATH__/g, v.path || '/vless')
    .replace(/__DOT_CLASS__/g, running ? '' : 'off')
    .replace(/__STATE_TEXT__/g, running ? '服务运行中' : '服务未运行');
  return html;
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
function containerStats() {
  const now = Date.now();
  if (statsCache.data && now - statsCache.at < 2000) return statsCache.data;
  let containers = [];
  try {
    // 一次拿全部容器的单行 JSON 快照；--format 用 Go 模板拼接字段，Tab 分隔避免字段内含空格干扰
    const fmt = '{{.Name}}\t{{.ID}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.NetIO}}\t{{.BlockIO}}\t{{.PIDs}}';
    const out = execFileSync('docker', ['stats', '--no-stream', '--no-trunc', '--format', fmt], {
      encoding: 'utf8', timeout: 12000,
    });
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
  } catch (e) {
    // docker stats 失败时仍返回空数组，前端展示降级信息
  }
  // 补全状态/镜像/端口（docker ps，含停止容器另计）
  let meta = {};
  try {
    const out = execFileSync('docker', ['ps', '-a', '--format', '{{.Names}}\t{{.Status}}\t{{.Image}}\t{{.Ports}}'], {
      encoding: 'utf8', timeout: 8000,
    });
    out.trim().split('\n').filter(Boolean).forEach((line) => {
      const p = line.split('\t');
      meta[p[0]] = { status: p[1] || '', image: p[2] || '', ports: p[3] || '' };
    });
  } catch (_) {}
  containers.forEach((c) => Object.assign(c, meta[c.name] || {}));
  // 磁盘占用
  let disk = null;
  try {
    disk = execFileSync('df', ['-h', '/workspace', '/var/lib/docker'], { encoding: 'utf8', timeout: 5000 });
  } catch (_) {}

  const data = {
    ts: new Date().toISOString(),
    host: PUBLIC_HOST,
    containers,
    uptime: (() => { try { return fs.readFileSync('/proc/uptime', 'utf8').split(' ')[0]; } catch (_) { return ''; } })(),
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

// ---------------------------------------------------------------------------
// 路径改写
// ---------------------------------------------------------------------------
function upstreamPath(reqPathname, reqSearch) {
  if (reqPathname === '/devbox-home' || reqPathname === '/devbox-home/') {
    return '/' + (reqSearch || '');
  }
  return reqPathname + (reqSearch || '');
}

// magpie 面板在 key 校验成功后会返回 303 Location:/ —— 在同域门户下会被浏览器
// 带回导航首页（根路径），表现为「magpie 进不去」。这里把裸根重定向改写回 /magpie/。
function rewriteLocation(reqPathname, statusCode, location) {
  if (!location) return location;
  if (statusCode < 300 || statusCode >= 400) return location;
  if (!reqPathname.startsWith('/magpie')) return location;
  if (location === '/' || location === '') return '/magpie/';
  return location;
}

function proxyHeaders(req) {
  return Object.assign({}, req.headers, {
    host: PUBLIC_HOST,
    'x-forwarded-host': PUBLIC_HOST,
    'x-forwarded-proto': 'https',
  });
}

function proxyRequest(req, res, pathname) {
  const u = new URL(req.url, 'http://' + PUBLIC_HOST);
  const target = upstreamPath(u.pathname, u.search);

  const opts = {
    hostname: UPSTREAM.host,
    port: UPSTREAM.port,
    method: req.method,
    path: target,
    headers: proxyHeaders(req),
  };

  const upstream = http.request(opts, (upRes) => {
    const outHeaders = Object.assign({}, upRes.headers);
    // 修正 magpie key 校验后的裸根重定向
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
    } else {
      res.end();
    }
  });

  req.pipe(upstream);
}

function proxyUpgrade(req, socket, head) {
  const u = new URL(req.url, 'http://' + PUBLIC_HOST);
  const target = upstreamPath(u.pathname, u.search);

  const upstream = http.request({
    hostname: UPSTREAM.host,
    port: UPSTREAM.port,
    method: req.method,
    path: target,
    headers: proxyHeaders(req),
  });

  // 关键修复：原实现手写 101 响应丢失了上游 Sec-WebSocket-Accept，浏览器校验失败
  // 导致 /term/ 终端连不上。改为原样透传上游 101 的全部响应头。
  upstream.on('upgrade', (upRes, upSocket, upHead) => {
    const statusLine = 'HTTP/1.1 ' + (upRes.statusCode || 101) + ' ' + (upRes.statusMessage || 'Switching Protocols') + '\r\n';
    let head = statusLine;
    for (const [k, v] of Object.entries(upRes.headers)) {
      if (Array.isArray(v)) v.forEach((x) => { head += k + ': ' + x + '\r\n'; });
      else head += k + ': ' + v + '\r\n';
    }
    head += '\r\n';
    socket.write(head);
    if (upHead && upHead.length) socket.write(upHead);
    upSocket.pipe(socket);
    socket.pipe(upSocket);
  });

  upstream.on('error', () => {
    try { socket.destroy(); } catch (_) {}
  });

  if (head && head.length) upstream.write(head);
  upstream.end();
}

// ---------------------------------------------------------------------------
// 主路由
// ---------------------------------------------------------------------------
const server = http.createServer((req, res) => {
  let pathname;
  try {
    pathname = new URL(req.url, 'http://' + PUBLIC_HOST).pathname;
  } catch (_) {
    pathname = req.url;
  }

  if (pathname === '/' || pathname === '/index.html') {
    res.writeHead(200, {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-cache',
    });
    res.end(renderIndex());
    return;
  }

  // 容器监控页 + API（同域，复用 sharecode 鉴权）
  if (pathname === '/monitor' || pathname === '/monitor/' || pathname === '/monitor/index.html') {
    let html = fs.readFileSync(MONITOR_FILE, 'utf8');
    html = html.replace(/__PUBLIC_ORIGIN__/g, PUBLIC_ORIGIN);
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' });
    res.end(html);
    return;
  }
  if (pathname === '/monitor/api/stats') {
    sendJson(res, 200, containerStats());
    return;
  }
  if (pathname === '/monitor/api/health') {
    sendJson(res, 200, { ok: true, ts: new Date().toISOString() });
    return;
  }

  // VPN 说明页（同域；/vless/* 协议路径不走这里，继续透传到 Xray）
  if (pathname === '/vpn' || pathname === '/vpn/' || pathname === '/vpn/index.html') {
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' });
    res.end(renderVpn());
    return;
  }
  if (pathname === '/vpn/api/status') {
    sendJson(res, 200, vpnStatus());
    return;
  }

  proxyRequest(req, res, pathname);
});

server.on('upgrade', proxyUpgrade);

server.listen(PORT, '0.0.0.0', () => {
  console.log(`[wb-portal] listening on 0.0.0.0:${PORT}, upstream ${UPSTREAM.host}:${UPSTREAM.port}`);
});
