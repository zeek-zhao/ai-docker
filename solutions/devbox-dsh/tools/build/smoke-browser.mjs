// smoke-browser.mjs —— 工具层构建期冒烟（E4 D1）：headless 打开 about:blank
import { chromium } from "/opt/e2e/node_modules/playwright-core/index.mjs";
import { existsSync } from "node:fs";

const candidates = ["/usr/bin/google-chrome", "/usr/bin/google-chrome-stable", "/usr/bin/chromium", "/usr/bin/chromium-browser"];
const exe = candidates.find((p) => existsSync(p));
if (!exe) { console.error("smoke-browser: 未找到浏览器二进制"); process.exit(1); }

const browser = await chromium.launch({ executablePath: exe, args: ["--no-sandbox", "--headless=new"] });
const page = await browser.newPage();
await page.goto("about:blank");
const title = await page.title();
await browser.close();
console.log(`smoke-browser: about:blank OK（${exe}，title="${title}"）`);
