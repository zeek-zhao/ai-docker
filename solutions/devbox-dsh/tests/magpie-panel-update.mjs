#!/usr/bin/env node
// magpie-panel-update.mjs —— v12 §6 MG6：Magpie 面板升级半自动 E2E（Playwright）
// 前置：MAGPIE_E2E_URL（面板入口，如 http://127.0.0.1:8080/magpie/）+ MAGPIE_E2E_KEY（?k= 兑换 key）
//       + 容器内已安装 playwright（npm i -g playwright && npx playwright install chromium）
// 行为：带 key 进面板 → 记录插件当前版本 → 点更新 → 等待完成 → 断言版本/加载状态变化。
// 说明：选择器以面板当前 UI 为准；失败时输出页面标题与按钮摘要辅助校准（不静默通过）。
import { chromium } from 'playwright';

const URL = process.env.MAGPIE_E2E_URL;
const KEY = process.env.MAGPIE_E2E_KEY;
if (!URL || !KEY) { console.error('缺 MAGPIE_E2E_URL/MAGPIE_E2E_KEY'); process.exit(1); }

const sep = URL.includes('?') ? '&' : '?';
const entry = `${URL}${sep}k=${encodeURIComponent(KEY)}`;
const browser = await chromium.launch();
const page = await browser.newPage();
try {
  await page.goto(entry, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await page.waitForLoadState('networkidle', { timeout: 15000 }).catch(() => {});

  // 记录更新前插件版本快照（页面任意可读的版本文本）
  const before = await page.evaluate(() => document.body.innerText.match(/[\w@./-]+\s*v?\d+\.\d+\.\d+[^ \n]*/g)?.slice(0, 10) ?? []);

  // 触发更新：优先匹配「更新/升级/Update」按钮
  const btn = page.getByRole('button', { name: /更新|升级|update/i }).first()
    ?? page.locator('button:has-text("更新"), button:has-text("Update")').first();
  await btn.click({ timeout: 10000 });

  // 等待完成提示或页面刷新（宽松等待，完成判定以版本快照变化为准）
  await page.waitForLoadState('networkidle', { timeout: 60000 }).catch(() => {});
  await page.waitForTimeout(3000);

  const after = await page.evaluate(() => document.body.innerText.match(/[\w@./-]+\s*v?\d+\.\d+\.\d+[^ \n]*/g)?.slice(0, 10) ?? []);
  console.log('before:', JSON.stringify(before));
  console.log('after:', JSON.stringify(after));
  if (JSON.stringify(before) === JSON.stringify(after)) {
    console.error('版本快照无变化——若面板确认更新成功请人工核对选择器并校准本脚本（不得静默通过）');
    process.exit(1);
  }
  console.log('MG6 PASS：面板升级后版本快照变化');
} finally {
  await browser.close();
}
