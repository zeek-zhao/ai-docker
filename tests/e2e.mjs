// M33 O2：无头浏览器 E2E（E1 认证门 / E3 DSH token 登录 / E4 Magpie 导航）
// 运行环境：devbox 容器内（系统依赖已随镜像预装，M28）
// 前置 env：BASE_URL（https://127.0.0.1:8080）、DEV_PASSWORD、DSH_TOKEN、E2E_SHOTS（截图输出目录）
// 用法（CI/本地同款）：
//   cd /tmp/e2e && npm i playwright@1.49.1 --no-fund --no-audit
//   npx playwright install chromium-headless-shell
//   BASE_URL=... DEV_PASSWORD=... DSH_TOKEN=... node e2e.mjs
import { chromium } from 'playwright';

const BASE = process.env.BASE_URL || 'https://127.0.0.1:8080';
const PW = process.env.DEV_PASSWORD;
const TOK = process.env.DSH_TOKEN || '';
const MK = process.env.MAGPIE_KEY || '';
const SHOTS = process.env.E2E_SHOTS || '/tmp/e2e-shots';
const fails = [];
const ok = (name) => console.log(`PASS ${name}`);
const bad = (name, e) => { fails.push(name); console.log(`FAIL ${name}: ${e?.message || e}`); };

const browser = await chromium.launch({ executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE || undefined, args: ['--ignore-certificate-errors'] });
const ctx = await browser.newContext({ ignoreHTTPSErrors: true });
const page = await ctx.newPage();

// E1 认证门
try {
  await page.goto(`${BASE}/`, { waitUntil: 'domcontentloaded', timeout: 30000 });
  if (!/\/login/.test(page.url())) throw new Error(`未跳登录页: ${page.url()}`);
  await page.fill('input[placeholder*="用户名"], input[name="username"]', 'dev');
  await page.fill('input[type="password"]', PW);
  await page.click('button:has-text("登录")');
  await page.waitForURL(u => !/\/login/.test(String(u)), { timeout: 20000 });
  ok('E1 认证门（302→登录→表单登录→主页）');
  await page.screenshot({ path: `${SHOTS}/e2e-e1-home.png` });
} catch (e) { bad('E1 认证门', e); }

// E3 DSH token 登录
try {
  if (!TOK) throw new Error('DSH_TOKEN 为空');
  await page.goto(`${BASE}/dsh/?${TOK}`, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await page.waitForFunction(() => /Chief|DeepSeek/i.test(document.title), null, { timeout: 30000 });
  ok(`E3 DSH 登录（title=${await page.title()}）`);
  await page.screenshot({ path: `${SHOTS}/e2e-e3-dsh.png` });
} catch (e) { bad('E3 DSH 登录', e); }

// E4 Magpie 导航
try {
  await page.goto(`${BASE}/magpie/${MK ? '?k=' + encodeURIComponent(MK) : ''}`, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await page.waitForTimeout(1500);
  const body = await page.textContent('body');
  // 中英双语导航兼容；任一语言齐全即通过
  const sets = [
    ['Agents', 'Sessions', 'Library', 'Routing', 'Gateway'],
    ['智能体', '会话', '资源库', '路由', '网关'],
  ];
  const missing = sets.map(need => need.filter(n => !body.includes(n)));
  if (missing.every(m => m.length)) {
    console.log('E4 DEBUG key=', MK ? 'yes' : 'NO', 'body:', (body || '').replace(/\s+/g, ' ').slice(0, 300));
    throw new Error(`缺导航(英): ${missing[0].join(',')} / (中): ${missing[1].join(',')}`);
  }
  ok('E4 Magpie 五区导航齐全');
  await page.screenshot({ path: `${SHOTS}/e2e-e4-magpie.png` });
} catch (e) { bad('E4 Magpie 导航', e); }

await browser.close();
if (fails.length) { console.log(`E2E 结果：${fails.length} 项失败`); process.exit(1); }
console.log('E2E 结果：全部通过');
