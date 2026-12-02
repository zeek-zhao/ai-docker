'use strict';
// =============================================================================
// wb-portal —— WorkBuddy 公网门户：导航页 + 反向代理 AI DevBox
// 分支：deploy/workbuddy
// 职责：
//   - 监听 $PORT（发布平台注入），0.0.0.0 绑定
//   - / 与 /index.html → 返回导航页（含全部 DevBox 服务卡片）
//   - /devbox-home → 反代到 DevBox 首页（/）
//   - 其余所有路径 → 透传反代到 DevBox 网关 127.0.0.1:8080
//   - 支持 WebSocket 升级（ttyd Web 终端、DSH 依赖）
//   - 透传 Set-Cookie / Location（DevBox 用相对路径，天然同域可用）
// 说明：发布网关已对整域做 sharecode 鉴权（__wb_rsc cookie，Path=/），
//       故所有子路径自动复用同一鉴权，无需逐卡片携带 sharecode。
// =============================================================================

const http = require('http');
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const PORT = Number(process.env.PORT || 3000);
const UPSTREAM = { host: '127.0.0.1', port: 8080 };
const PUBLIC_HOST = process.env.PUBLIC_HOST || 'a6bd1092e395a48f7.apps.workbuddy.host';
const INDEX_FILE = path.join(__dirname, 'index.html');
const DEVBOX_CONTAINER = process.env.DEVBOX_CONTAINER || 'workbuddy-devbox';

// DevBox 的 DSH token / Magpie key 每次容器重启都会变化，按当前实际值注入导航页。
let tokenCache = { token: '', key: '', at: 0 };
function devboxTokens() {
  const now = Date.now();
  if (now - tokenCache.at < 15000 && tokenCache.token && tokenCache.key) return tokenCache;
  let token = '', key = '';
  try {
    const url = execFileSync('docker', ['exec', DEVBOX_CONTAINER, 'sh', '-c', 'cat /run/devbox/dsh/url.txt 2>/dev/null'], { encoding: 'utf8', timeout: 5000 });
    const m = url.match(/token=([A-Za-z0-9._-]+)/);
    if (m) token = m[1];
  } catch (_) {}
  try {
    const svc = execFileSync('docker', ['exec', DEVBOX_CONTAINER, 'sh', '-c', 'grep -oE "magpie/\\?k=[A-Za-z0-9]+" /run/devbox/SERVICES.md 2>/dev/null | head -1'], { encoding: 'utf8', timeout: 5000 });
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

// 需要把 DevBox 首页挂到独立路径（根路径被导航页占用）
function upstreamPath(reqPathname, reqSearch) {
  if (reqPathname === '/devbox-home' || reqPathname === '/devbox-home/') {
    return '/' + (reqSearch || '');
  }
  return reqPathname + (reqSearch || '');
}

function proxyRequest(req, res) {
  const u = new URL(req.url, 'http://' + PUBLIC_HOST);
  const target = upstreamPath(u.pathname, u.search);

  const headers = Object.assign({}, req.headers, {
    host: PUBLIC_HOST,
    'x-forwarded-host': PUBLIC_HOST,
    'x-forwarded-proto': 'https',
  });

  const opts = {
    hostname: UPSTREAM.host,
    port: UPSTREAM.port,
    method: req.method,
    path: target,
    headers,
  };

  const upstream = http.request(opts, (upRes) => {
    const outHeaders = Object.assign({}, upRes.headers);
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

  const headers = Object.assign({}, req.headers, {
    host: PUBLIC_HOST,
    'x-forwarded-host': PUBLIC_HOST,
    'x-forwarded-proto': 'https',
  });

  const upstream = http.request({
    hostname: UPSTREAM.host,
    port: UPSTREAM.port,
    method: req.method,
    path: target,
    headers,
  });

  upstream.on('upgrade', (upRes, upSocket, upHead) => {
    socket.write(
      'HTTP/1.1 101 Switching Protocols\r\n' +
      'Upgrade: websocket\r\n' +
      'Connection: Upgrade\r\n' +
      (upRes.headers['sec-websocket-protocol']
        ? 'Sec-WebSocket-Protocol: ' + upRes.headers['sec-websocket-protocol'] + '\r\n'
        : '') +
      '\r\n'
    );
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

  proxyRequest(req, res);
});

server.on('upgrade', proxyUpgrade);

server.listen(PORT, '0.0.0.0', () => {
  console.log(`[wb-portal] listening on 0.0.0.0:${PORT}, upstream ${UPSTREAM.host}:${UPSTREAM.port}`);
});
