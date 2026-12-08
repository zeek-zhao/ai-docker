// devbox 全服务浏览器 E2E：认证门 + 首页 + Web终端 + 文件共享 + DSH + Magpie + MCP 网关
// （容器监控/VPN 说明页属 workbuddy 门户独立部署，由 browser-e2e.py 覆盖，不在本脚本范围）
// 运行环境：devbox 容器内（系统依赖已随镜像预装，M28）
// 前置 env：BASE_URL（https://127.0.0.1:8080）、DEV_PASSWORD、DSH_TOKEN、MAGPIE_KEY、E2E_SHOTS（截图目录）
//   MAGPIE_KEY 缺省读容器 /var/lib/devbox/magpie-web-key（W3-4：配置优先/空则随机持久化）
// 用法（CI/本地同款）：
//   cd /tmp/e2e && npm i playwright@1.49.1 --no-fund --no-audit
//   （浏览器走系统 Google Chrome/Chromium，无需 playwright install）
//   BASE_URL=... DEV_PASSWORD=... DSH_TOKEN=... node e2e.mjs
// 每个服务断言「页面真实渲染/关键内容」而非仅 HTTP 200，保证服务不但起来还能用。
// 每个服务用独立 page（共享已登录 ctx），单个失败不级联影响其他服务。
// I9 真机开关：RUN_SKIP_CASES=1 用于一键放开"浏览器 MCP / 公网域名 / 第二台机器 / VPN 真实出口"
//   这类沙箱不可测用例；本脚本在容器内跑本地 127.0.0.1，属常驻门禁，不因该开关跳过。
import { chromium } from 'playwright';
import fs from 'node:fs';

const BASE = (process.env.BASE_URL || 'https://127.0.0.1:8080').replace(/\/$/, '');
const PW = process.env.DEV_PASSWORD;
const TOK = process.env.DSH_TOKEN || '';
// W3-4：env 优先（CI 从 SERVICES.md 解析传入）；否则读容器持久化 key
let _mk = process.env.MAGPIE_KEY || '';
if (!_mk) { try { _mk = fs.readFileSync('/var/lib/devbox/magpie-web-key', 'utf8').trim(); } catch (_) {} }
const MK = _mk;
const SHOTS = process.env.E2E_SHOTS || '/tmp/e2e-shots';
const results = [];
const ok = (name, detail) => { results.push({ name, pass: true }); console.log(`PASS ${name}${detail ? ' — ' + detail : ''}`); };
const bad = (name, e) => { results.push({ name, pass: false }); console.log(`FAIL ${name}: ${e?.message || e}`); };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = await chromium.launch({
  executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE || undefined,
  args: ['--ignore-certificate-errors'],
});
const ctx = await browser.newContext({ ignoreHTTPSErrors: true });

// 复用同一已认证上下文，每个服务独立 page（避免单个导航失败级联）。
async function newPage() { return ctx.newPage(); }
async function navigate(p, path, { timeout = 30000 } = {}) {
  await p.goto(`${BASE}${path}`, { waitUntil: 'domcontentloaded', timeout });
  await sleep(600);
}
async function bodyText(p) { return (await p.textContent('body').catch(() => '')) || ''; }
async function shot(p, n) {
  try { await p.screenshot({ path: `${SHOTS}/${n}.png` }); } catch (_) {}
}
async function close(p) { try { await p.close(); } catch (_) {} }
// HTTP 层探针（不依赖登录态的网关健康端点）
async function apiProbe(path, { max = 300 } = {}) {
  const r = await ctx.request.get(`${BASE}${path}`, { timeout: 15000, ignoreHTTPSErrors: true });
  return { status: r.status(), text: (await r.text().catch(() => '')).slice(0, max) };
}

// ---- E1 认证门（302→登录→表单登录→主页；用主页面建立登录态）----
{
  const p = await newPage();
  try {
    await navigate(p, '/');
    if (!/\/login/.test(p.url())) throw new Error(`未跳登录页: ${p.url()}`);
    await p.fill('input[placeholder*="用户名"], input[name="username"]', 'dev');
    await p.fill('input[type="password"]', PW || '');
    await p.click('button:has-text("登录")');
    await p.waitForURL((u) => !/\/login/.test(String(u)), { timeout: 20000 });
    ok('E1 认证门（跳转登录→表单登录→进入主页）');
    await shot(p, 'e2e-e1-home');
  } catch (e) { bad('E1 认证门', e); }
  await close(p);
}

// ---- E2 首页导航中心（服务卡片真实渲染）----
{
  const p = await newPage();
  try {
    await navigate(p, '/');
    const html = await p.content();
    // v18 P1（RF-006 E4 复验修正）：/ 由 gethomepage 提供（workbuddy 门户是独立部署），
    // 卡片名以 gen-homepage-yaml.sh 实际生成的 services.yaml 为准；
    // 旧清单里的「VPN 代理/DevBox 控制台/Magpie 面板」属门户命名，homepage 上不存在 → 恒 2/5。
    const cards = ['Web 终端', '文件共享', 'Magpie', 'DSH', '系统视图'];
    const hit = cards.filter((c) => html.includes(c)).length;
    if (hit < 3) throw new Error(`服务卡片命中不足: ${hit}/${cards.length}`);
    ok(`E2 首页导航中心（服务卡片命中 ${hit}/${cards.length}）`);
    await shot(p, 'e2e-e2-homepage');
  } catch (e) { bad('E2 首页导航中心', e); }
  await close(p);
}

// ---- E3 Web 终端（ttyd，进程/页面真实渲染）----
{
  const p = await newPage();
  try {
    await navigate(p, '/term/');
    await sleep(1500);
    const content = await bodyText(p);
    const title = await p.title();
    const rendered = (await p.locator('.xterm, .xterm-screen, canvas').count().catch(() => 0)) > 0;
    const kw = /ttyd|terminal|终端|zsh|bash/i.test(title + content);
    if (!rendered && !kw) throw new Error(`终端未渲染: title=${title} body=${content.slice(0, 80)}`);
    ok(`E3 Web 终端（rendered=${rendered}, kw=${kw}）`);
    await shot(p, 'e2e-e3-terminal');
  } catch (e) { bad('E3 Web 终端', e); }
  await close(p);
}

// ---- E4 文件共享（filebrowser 真实渲染）----
{
  const p = await newPage();
  try {
    await navigate(p, '/file-share/');
    await sleep(1200);
    const content = await bodyText(p);
    const title = await p.title();
    const rendered = (await p.locator('#filebrowser, .filebrowser, [id*="file"], [class*="file"]').count().catch(() => 0)) > 0;
    const kw = /file|文件|filebrowser/i.test(title + content);
    if (!rendered && !kw) throw new Error(`文件共享未渲染: title=${title} body=${content.slice(0, 80)}`);
    ok(`E4 文件共享（rendered=${rendered}, kw=${kw}）`);
    await shot(p, 'e2e-e4-fileshare');
  } catch (e) { bad('E4 文件共享', e); }
  await close(p);
}

// ---- E5 DSH token 登录（标题/正文命中）----
{
  const p = await newPage();
  try {
    if (!TOK) throw new Error('DSH_TOKEN 为空');
    await navigate(p, `/dsh/?${TOK}`);
    await p.waitForFunction(() => /Chief|DeepSeek/i.test(document.title), null, { timeout: 30000 }).catch(() => {});
    const title = await p.title();
    const content = await bodyText(p);
    if (!/Chief|DeepSeek|dsh|harness/i.test(title + content)) throw new Error(`DSH 未渲染: title=${title}`);
    ok(`E5 DSH 登录（title=${title}）`);
    await shot(p, 'e2e-e5-dsh');
  } catch (e) { bad('E5 DSH 登录', e); }
  await close(p);
}

// ---- E6 Magpie 面板（五区导航 + 默认 key）----
{
  const p = await newPage();
  try {
    await navigate(p, `/magpie/?k=${encodeURIComponent(MK)}`);
    await sleep(1800);
    const body = await bodyText(p);
    const words = ['Agents', 'Sessions', 'Library', 'Routing', 'Gateway', '智能体', '会话', '资源库', '路由', '网关', 'Plugins', 'MCP'];
    const hit = words.filter((n) => body.includes(n)).length;
    if (hit < 3) throw new Error(`导航命中不足: ${hit}/${words.length}（key=${MK}）`);
    ok(`E6 Magpie 面板（导航命中 ${hit}/${words.length}, key=${MK}）`);
    await shot(p, 'e2e-e6-magpie');
  } catch (e) { bad('E6 Magpie 面板', e); }
  await close(p);
}

// 注：容器监控 /monitor 与 VPN 说明 /vpn 属 workbuddy 门户独立部署（portal/server.js，见 browser-e2e.py），
//     不在 devbox 单容器服务内（devbox 的 9090 是 Go authgate，仅 /verify /login；3000 是 homepage），故此处不测。

// ---- E7 MCP 网关（/v1/models 返回 JSON，Magpie 网关真实可用）----
try {
  const r = await apiProbe('/v1/models', { max: 4096 });
  if (r.status !== 200) throw new Error(`/v1/models 异常: ${r.status} ${r.text}`);
  if (!/"data"\s*:/.test(r.text)) throw new Error(`/v1/models 非预期 JSON: ${r.text}`);
  ok('E7 MCP 网关（/v1/models 200 JSON）');
} catch (e) { bad('E7 MCP 网关', e); }

await browser.close();
const failed = results.filter((r) => !r.pass);
console.log(`\n==== E2E 汇总: ${results.length - failed.length} PASS / ${failed.length} FAIL ====`);
if (failed.length) { console.log('失败项: ' + failed.map((r) => r.name).join(', ')); process.exit(1); }
console.log('全部通过');
