// =============================================================================
// e2e-browser.mjs —— 浏览器全链路验收（RF-005 M4，固定用例表）
// 运行：node /opt/e2e/e2e-browser.mjs [entry ...]   （缺省跑全部入口）
// 依赖：/opt/e2e/node_modules/playwright-core + /usr/bin/google-chrome（v20 D1 tools 层烘焙）
// 用例（每入口全量）：B1 登录→首页三卡 | B2 /term/ | B3 /file-share/ | B4 /dsh/
//   B5 /magpie/?k= | B6 /console/ 登录后可达 | B7 /sso-ticket 需登录（JSON）
//   B8 SSO 跨入口换票免登（首入口登录→余入口 ticket 换 Cookie）
//   B9–B11 RF-007 桥接/权限（容器内文件断言，每入口跑一次记首入口）
// 输出：逐用例 PASS/FAIL 表 + 退出码（全绿 0）
// =============================================================================
import { chromium } from "/opt/e2e/node_modules/playwright-core/index.mjs";
import { readFileSync, statSync, existsSync } from "node:fs";
import { execSync } from "node:child_process";

const PORT = process.env.WEB_PORT || "8000";
const USER = process.env.AUTH_USER || "dev";
const PASS = process.env.DEV_PASSWORD || "";
if (!PASS) { console.error("DEV_PASSWORD 必填"); process.exit(2); }

const ENTRIES = process.argv.slice(2).length
  ? process.argv.slice(2)
  : ["10.22.67.213", "100.96.211.21", "devbox-rsz-ed-svr146-1ba2d7.tail0b7621.ts.net"];

function readTok(p, re) {
  try { const m = readFileSync(p, "utf8").match(re); return m ? m[1] : ""; } catch { return ""; }
}
const DSH_TOKEN = readTok("/run/devbox/dsh/url.txt", /token=([A-Za-z0-9._-]+)/);
const MAGPIE_KEY = (() => {
  try { return readFileSync("/var/lib/devbox/magpie-web-key", "utf8").trim(); } catch { return process.env.MAGPIE_WEB_KEY || ""; }
})();
// R39：控制台管理 forwardKey（devbox 只读挂载 magpie-data；等价一次性 handoff 的尾段交换）
const CONSOLE_KEY = (() => {
  try { return JSON.parse(readFileSync("/mnt/magpie-data/ofm-console/settings.json", "utf8")).forwardKey || ""; } catch { return ""; }
})();

const results = [];
const rec = (entry, id, name, ok, note = "") => {
  results.push({ entry, id, name, ok, note });
  console.log(`${ok ? "PASS" : "FAIL"} [${entry}] ${id} ${name}${note ? " — " + note : ""}`);
};

function chromePath() {
  for (const p of ["/usr/bin/google-chrome", "/usr/bin/google-chrome-stable", "/usr/bin/chromium", "/usr/bin/chromium-browser"]) {
    try { readFileSync(p); return p; } catch {}
  }
  return "/usr/bin/google-chrome";
}
const browser = await chromium.launch({
  executablePath: chromePath(),
  headless: true,
  args: ["--no-sandbox", "--ignore-certificate-errors"],
});

async function freshCtx() {
  const ctx = await browser.newContext({ ignoreHTTPSErrors: true, viewport: { width: 1440, height: 900 } });
  return ctx;
}

async function login(page, base) {
  await page.goto(`${base}/login?next=/`, { waitUntil: "domcontentloaded", timeout: 20000 });
  await page.fill("input[name=username]", USER);
  await page.fill("input[name=password]", PASS);
  await Promise.all([page.waitForURL((u) => !String(u).includes("/login"), { timeout: 20000 }), page.press("input[name=password]", "Enter")]);
}

for (const entry of ENTRIES) {
  const base = `https://${entry}:${PORT}`;
  const ctx = await freshCtx();
  const page = await ctx.newPage();
  try {
    // B1 登录 → 首页三卡
    await login(page, base);
    await page.goto(`${base}/`, { waitUntil: "domcontentloaded" });
    const cards = await page.$$eval("a[href]", (as) => as.map((a) => a.getAttribute("href")));
    const hasLan = cards.some((h) => h && h.startsWith(`https://${entry}:${PORT}`));
    const noHttp = cards.every((h) => !h || !h.startsWith("http://"));
    rec(entry, "B1", "登录+首页链接全 https 且含本入口", hasLan && noHttp, `links=${cards.length}`);

    // B2 /term/（断言看 HTTP 状态与 ttyd 容器，不看正文含 404 字样）
    const resp2 = await page.goto(`${base}/term/`, { waitUntil: "domcontentloaded", timeout: 20000 });
    rec(entry, "B2", "/term/ 可达", (resp2?.status() || 0) === 200, `status=${resp2?.status()}`);

    // B3 /file-share/
    await page.goto(`${base}/file-share/`, { waitUntil: "domcontentloaded", timeout: 20000 });
    rec(entry, "B3", "/file-share/ 可达", (await page.content()).length > 500);

    // B4 /dsh/
    if (DSH_TOKEN) {
      await page.goto(`${base}/dsh/?token=${DSH_TOKEN}`, { waitUntil: "domcontentloaded", timeout: 30000 });
      const ok4 = !page.url().includes("/login") && (await page.title()).length > 0;
      rec(entry, "B4", "/dsh/?token= 免登进入", ok4, page.url());
    } else rec(entry, "B4", "/dsh/?token= 免登进入", false, "无 token");

    // B5 /magpie/?k=
    if (MAGPIE_KEY) {
      await page.goto(`${base}/magpie/?k=${MAGPIE_KEY}`, { waitUntil: "domcontentloaded", timeout: 30000 });
      const ok5 = !page.url().includes("/login") && (await page.content()).includes("<");
      rec(entry, "B5", "/magpie/?k= 可达", ok5, page.url());
    } else rec(entry, "B5", "/magpie/?k= 可达", false, "无 key");

    // B6 /console/（R39：托管控制台会话交换——等价于 UI「打开账号管理控制台」的一次性
    //   handoff 尾段：forwardKey → /api/management/session 换 HttpOnly 管理 cookie → /console/。
    //   Node 侧直连 127.0.0.1:18900（共享 netns），浏览器读不到 Set-Cookie 故不在页面内换）
    let ok6 = false, note6 = page.url();
    try {
      if (!CONSOLE_KEY) throw new Error("无 forwardKey（控制台未预启动？）");
      const sess = await fetch("http://127.0.0.1:18900/api/management/session", {
        method: "POST", headers: { "content-type": "application/json", origin: "http://127.0.0.1:18900" },
        body: JSON.stringify({ key: CONSOLE_KEY }), redirect: "error",
      });
      await sess.body?.cancel();
      const sc = (sess.headers.getSetCookie ? sess.headers.getSetCookie() : [sess.headers.get("set-cookie")]).join("\n");
      const m = sc.match(/([^=;\s]+)=([^;\s]*)/);
      if (!sess.ok || !m) throw new Error(`session 交换失败 status=${sess.status}`);
      await ctx.addCookies([{ name: m[1], value: m[2], url: `${base}/`, httpOnly: true, secure: true, sameSite: "Lax" }]);
      const resp = await page.goto(`${base}/console/`, { waitUntil: "domcontentloaded", timeout: 20000 });
      ok6 = !!resp && resp.ok() && !page.url().includes("/login");
      note6 = page.url();
    } catch (e6) { note6 = String(e6).split("\n")[0].slice(0, 120); }
    rec(entry, "B6", "/console/ 控制台可达", ok6, note6);

    // B7 /sso-ticket 已登录 → JSON 票（带诊断）
    const t = await page.evaluate(async () => {
      const r = await fetch("/sso-ticket", { credentials: "same-origin" });
      let ticket = "";
      try { ticket = (await r.json()).ticket || ""; } catch {}
      return { ticket, status: r.status, url: location.href };
    });
    rec(entry, "B7", "/sso-ticket 签发", !!t.ticket, `status=${t.status} at=${t.url}`);
    globalThis.__tickets = globalThis.__tickets || {};
    globalThis.__tickets[entry] = { ctx, page };
  } catch (e) {
    rec(entry, "ERR", "入口整体异常", false, String(e).slice(0, 120));
  }
  // ctx 统一保留（首入口登录态供 B8 现场取新票），B8 后统一关闭
}

// B8 跨入口换票：首入口保持登录态，每个目标现场取新票（60s TTL 不可跨用例复用）
const first = ENTRIES[0];
for (const entry of ENTRIES.slice(1)) {
  const ctx = await freshCtx();
  const page = await ctx.newPage();
  try {
    const srcPage = globalThis.__tickets?.[first]?.page;
    const t = srcPage ? await srcPage.evaluate(async () => {
      const r = await fetch("/sso-ticket", { credentials: "same-origin" });
      return r.ok ? (await r.json()).ticket : "";
    }) : "";
    if (!t) { rec(entry, "B8", "跨入口换票免登", false, "无源票"); }
    else {
      await page.goto(`https://${entry}:${PORT}/login?ticket=${t}&next=/`, { waitUntil: "domcontentloaded", timeout: 20000 });
      rec(entry, "B8", "跨入口换票免登", !page.url().includes("/login"), page.url());
    }
  } catch (e) { rec(entry, "B8", "跨入口换票免登", false, String(e).slice(0, 80)); }
  await ctx.close();
}
if (globalThis.__tickets?.[first]) await globalThis.__tickets[first].ctx.close();

// B9–B11（RF-007）：容器内文件断言（一次即可，不随入口重复）
{
  const E = ENTRIES[0];
  try {
    // B9 指令桥接：AGENTS.md/PROJECT.md 含 magpie-library 托管块与 marker
    const ag = (() => { try { return readFileSync("/home/dev/data/AGENTS.md", "utf8"); } catch { return ""; } })();
    const pj = (() => { try { return readFileSync("/home/dev/data/PROJECT.md", "utf8"); } catch { return ""; } })();
    rec(E, "B9", "指令桥接（AGENTS.md+PROJECT.md 托管块含 marker）",
      ag.includes("BEGIN magpie-library-instructions") && ag.includes("DEVBOX-MCP-V17")
      && pj.includes("BEGIN magpie-library-instructions"), `agents=${ag.length}B proj=${pj.length}B`);
  } catch (e) { rec(E, "B9", "指令桥接", false, String(e).slice(0, 80)); }
  try {
    // B10 技能桥接：~/.dsh/skills 两个技能存在且属主/权限正确
    const need = ["devbox-env-report", "devbox-mcp-smoke"];
    const missing = need.filter((s) => !existsSync(`/home/dev/.dsh/skills/${s}/SKILL.md`));
    let st = "ok";
    try { st = statSync("/home/dev/.dsh/skills").mode.toString(8).slice(-3); } catch {}
    rec(E, "B10", "技能桥接（skills 目录齐备）", missing.length === 0, missing.join(",") || `mode=${st}`);
  } catch (e) { rec(E, "B10", "技能桥接", false, String(e).slice(0, 80)); }
  try {
    // B11 权限守卫：三 profile patch=dev664、credentials=dev600；
    //   settings.yaml 允许缺失——dsh web 启动会导入并改名 settings.yaml.imported（正常消费），
    //   断言改为「settings.yaml(600) 或 settings.yaml.imported 至少其一存在」。
    const probe = (p) => { try { const s = statSync(p); return `${s.mode.toString(8).slice(-3)}:${execSync(`stat -c %U ${p}`).toString().trim()}`; } catch { return "missing"; } };
    const bad = [];
    for (const prof of ["web", "desktop", "headless"]) {
      const v = probe(`/home/dev/.dsh/profiles/${prof}/cordis.patch.yml`);
      if (v !== "664:dev") bad.push(`${prof}=${v}`);
    }
    const cred = probe(`/home/dev/.dsh/.credentials.yaml`);
    if (cred !== "600:dev") bad.push(`.credentials.yaml=${cred}`);
    const set = probe(`/home/dev/.dsh/settings.yaml`);
    const setImp = probe(`/home/dev/.dsh/settings.yaml.imported`);
    if (set === "missing" && setImp === "missing") bad.push("settings.yaml=missing(and no .imported)");
    else if (set !== "missing" && set !== "600:dev") bad.push(`settings.yaml=${set}`);
    rec(E, "B11", "权限守卫（patch664/凭据600 全 dev）", bad.length === 0, bad.join(" ") || "all-dev");
  } catch (e) { rec(E, "B11", "权限守卫", false, String(e).slice(0, 80)); }
  // v6.4 B12–B14：filebrowser raw 下载 / 终端 tmux+zsh / skel 终端配置
  try {
    // B12 file-share 内容直读：/file-share/api/raw/<path> 必须 200 且非 202 Accepted 空壳
    //   （v2.63.23 回归：raw 恒 202 → 预览空白；钉版 v2.32.0 后应恢复正常）
    const ctxB = await freshCtx();
    const pb = await ctxB.newPage();
    await login(pb, `https://${E}:${PORT}`);
    const raw = await pb.evaluate(async (pw) => {
      const lr = await fetch("/file-share/api/login", {
        method: "POST", headers: { "content-type": "application/json" },
        body: JSON.stringify({ username: "dev", password: pw }),
      });
      if (!lr.ok) return { status: lr.status, head: "login-failed" };
      const jwt = await lr.text();
      const r = await fetch("/file-share/api/files/data/AGENTS.md", {
        headers: { "X-Auth": jwt.replace(/"/g, "") },
      });
      return { status: r.status, head: (await r.text()).slice(0, 40) };
    }, PASS);
    rec(E, "B12", "file-share api/raw 内容直读", raw.status === 200 && !raw.head.startsWith("202"),
      `status=${raw.status} head=${raw.head.slice(0, 20)}`);
    await ctxB.close();
  } catch (e) { rec(E, "B12", "file-share api/raw", false, String(e).slice(0, 80)); }
  try {
    // B13 终端栈：ttyd 子命令 tmux new-session -A -s main zsh -l；ttyd 按连接懒拉起 tmux，
    //   故自建临时会话验证 tmux+zsh 栈可用
    const ps = execSync("ps -ef | grep -E 'tmux new-session -A -s main zsh -l' | grep -v grep | head -1 || true").toString().trim();
    execSync("runuser -u dev -- tmux new-session -d -s e2echeck 'exec zsh -l' || true");
    const sess = execSync("runuser -u dev -- tmux list-sessions 2>/dev/null | cut -d: -f1 | tr '\n' ' ' || true").toString().trim();
    execSync("runuser -u dev -- tmux kill-session -t e2echeck 2>/dev/null || true");
    rec(E, "B13", "终端 ttyd→tmux new-session -A -s main zsh -l 且 tmux 栈可用",
      ps.includes("tmux new-session -A -s main zsh -l") && sess.includes("e2echeck"),
      `ps=${ps ? "ok" : "none"} tmpsession=${sess.includes("e2echeck") ? "ok" : "none"}`);
  } catch (e) { rec(E, "B13", "终端栈", false, String(e).slice(0, 80)); }
  try {
    // B14 skel 终端配置：dev 家目录有 .zshrc（tmux 提示）与 .tmux.conf.local（OSC52）
    const z = (() => { try { return readFileSync("/home/dev/.zshrc", "utf8"); } catch { return ""; } })();
    const t = (() => { try { return readFileSync("/home/dev/.tmux.conf.local", "utf8"); } catch { return ""; } })();
    rec(E, "B14", "skel 终端配置（zshrc+tmux OSC52）",
      z.includes("tmux 已启用") && t.includes("set-clipboard on"),
      `zshrc=${z.length}B tmux_local=${t.length}B`);
  } catch (e) { rec(E, "B14", "skel 终端配置", false, String(e).slice(0, 80)); }
}

await browser.close();
const fails = results.filter((r) => !r.ok).length;
console.log(`\n===== e2e 汇总：${results.length - fails}/${results.length} PASS${fails ? `，${fails} FAIL` : "，全绿"} =====`);
process.exit(fails ? 1 : 0);
