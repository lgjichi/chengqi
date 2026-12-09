import fs from "node:fs/promises";
import path from "node:path";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import { pathToFileURL } from "node:url";

const playwrightRoot = process.env.PLAYWRIGHT_PACKAGE
  || "C:/Program Files/WindowsApps/OpenAI.CodexPrimaryRuntime.v26-1207-868-0_26.1207.868.0_x64__3k8sg7r9htsxt/dependencies/node/node_modules/playwright/index.js";
const { chromium } = createRequire(playwrightRoot)(playwrightRoot);

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const outDir = path.join(root, "docs", "submissions", "assets");
const logDir = path.join(root, ".work", "paperwork-assets");
const edge = "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe";
const pageUrl = "http://127.0.0.1:58181/";

const DRAFT = "给清禾茶室做品牌官网视觉设计报价：视觉设计5天，报价8000元，外包0元；税率6%含税，目标毛利率45%，自有日成本1200元。签约当天收40%，第12天验收收60%。项目名为品牌官网设计，版本为AI草案。请起草完整条款。";
const REVISE = "把当前报价改为含税7200元，签约首付改为30%，第20天验收收70%，其他条款保持不变。";

const log = { rounds: [] };

function shotPath(name) {
  return path.join(outDir, name);
}

async function frame(page, selector, offset = 96) {
  const top = await page.locator(selector).evaluate((el) => el.getBoundingClientRect().top + window.scrollY);
  await page.evaluate((y) => window.scrollTo(0, Math.max(0, y)), top - offset);
  await page.waitForTimeout(150);
}

async function waitSettled(page) {
  await page.waitForFunction(() => {
    const status = document.querySelector("#ai-status")?.textContent || "";
    const running = status.includes("正在生成") || status.includes("正在按诊断") || status.includes("正在读取");
    return !running && document.querySelector("#ai-cancel")?.hidden !== false;
  }, null, { timeout: 70000 });
}

async function readProposal(page) {
  return page.evaluate(() => ({
    status: document.querySelector("#ai-status")?.textContent || "",
    badge: document.querySelector("#ai-badge")?.textContent || "",
    metrics: document.querySelector("#ai-metrics")?.innerText || "",
    source: document.querySelector("#ai-source")?.innerText || "",
    acceptEnabled: document.querySelector("#ai-accept") instanceof HTMLButtonElement && !document.querySelector("#ai-accept").disabled,
    repairVisible: document.querySelector("#ai-repair") instanceof HTMLElement && !document.querySelector("#ai-repair").hidden,
  }));
}

function matchesDraft(info) {
  return info.acceptEnabled
    && info.badge.includes("核验通过")
    && /8[, ]?000/.test(info.metrics)
    && /8000/.test(info.source)
    && /40%/.test(info.source)
    && /第\s*12天/.test(info.source);
}

function matchesRevise(info) {
  return info.acceptEnabled
    && info.badge.includes("核验通过")
    && /7200/.test(info.source)
    && /30%/.test(info.source)
    && /第\s*20天/.test(info.source)
    && info.metrics.includes("754.72")
    && info.metrics.includes("-8.83");
}

async function generate(page, label, match, options = {}) {
  await page.locator("#ai-send").click();
  await page.locator("#ai-status").filter({ hasText: /正在生成|草案已生成|草案已被/ }).waitFor({ timeout: 10000 });
  await waitSettled(page);
  let info = await readProposal(page);
  let repairUsed = false;
  let amountRetryUsed = false;
  if (!match(info) && info.repairVisible) {
    repairUsed = true;
    await page.locator("#ai-repair").click();
    await page.locator("#ai-status").filter({ hasText: /正在按诊断|草案已生成|草案已被/ }).waitFor({ timeout: 10000 });
    await waitSettled(page);
    info = await readProposal(page);
  }
  if (!match(info) && options.amountRetry) {
    amountRetryUsed = true;
    await page.locator("#ai-instruction").fill(`${REVISE}\n上一稿仍是含税8000，没有执行改价。交付物单价必须写成7200，付款保持30%和70%。`);
    await page.locator("#ai-send").click();
    await page.locator("#ai-status").filter({ hasText: /正在生成|草案已生成|草案已被/ }).waitFor({ timeout: 10000 });
    await waitSettled(page);
    info = await readProposal(page);
  }
  log.rounds.push({ label, repairUsed, amountRetryUsed, status: info.status, badge: info.badge, metrics: info.metrics, source: info.source });
  if (!match(info)) {
    const file = path.join(logDir, `${label}-mismatch.json`);
    await fs.writeFile(file, JSON.stringify(info, null, 2));
    throw new Error(`${label} 未达到金额故事，记录在 ${file}`);
  }
  return { info, repairUsed };
}

async function main() {
  await fs.mkdir(outDir, { recursive: true });
  await fs.mkdir(logDir, { recursive: true });
  const browser = await chromium.launch({
    executablePath: edge,
    headless: true,
  });
  const context = await browser.newContext({
    viewport: { width: 1760, height: 1000 },
    deviceScaleFactor: 2,
    locale: "zh-CN",
  });
  const page = await context.newPage();
  const blocked = [];
  await context.route("**/*", async (route) => {
    const url = new URL(route.request().url());
    const localPage = url.hostname === "127.0.0.1" && (url.port === "58181" || url.port === "18181");
    const diagramFile = url.protocol === "file:" && decodeURIComponent(url.pathname).replaceAll("\\", "/").endsWith("/docs/submissions/assets/architecture.svg");
    const allowed = localPage || diagramFile;
    if (!allowed) {
      blocked.push(url.href);
      await route.abort();
      return;
    }
    await route.continue();
  });
  try {
    await page.goto(pageUrl, { waitUntil: "domcontentloaded" });
    await page.locator("#parse-badge").filter({ hasText: "语法通过" }).waitFor({ timeout: 20000 });
    await page.locator("#ai-toggle").click();
    await page.locator("#ai-panel").waitFor();
    await page.locator(".ai-settings summary").click();
    await page.locator("#ai-test").click();
    await page.locator("#ai-status").filter({ hasText: "已连接" }).waitFor({ timeout: 20000 });
    await page.locator(".ai-settings summary").click();

    await page.locator("input[name='ai-mode'][value='draft']").check();
    await page.locator("#ai-instruction").fill(DRAFT);
    const draft = await generate(page, "draft-8000", matchesDraft);
    await page.locator("#ai-result").screenshot({ path: shotPath("ai-draft.png") });

    await page.locator("#ai-accept").click();
    await page.locator("#origin-pill").filter({ hasText: "AI" }).waitFor();
    await page.locator("#m-quote").filter({ hasText: "8,000.00" }).waitFor();

    await page.locator("input[name='ai-mode'][value='revise']").check();
    await page.locator("#ai-instruction").fill(REVISE);
    const revise = await generate(page, "revise-7200", matchesRevise, { amountRetry: true });
    if (revise.amountRetryUsed) log.note = "修订首轮核验通过但单价仍为8000，界面未提供诊断修正；脚本用真实生成按钮补发一轮明确改价。";
    await page.locator("#ai-result").screenshot({ path: shotPath("workbench-diff.png") });

    await page.locator("#ai-accept").click();
    await page.locator("#m-quote").filter({ hasText: "7,200.00" }).waitFor();
    const quoteButton = page.locator("#open-quote");
    await quoteButton.scrollIntoViewIfNeeded();
    if (await quoteButton.isDisabled()) throw new Error("客户报价按钮不可用");
    await quoteButton.click();
    const paperBox = page.locator("#client-paper");
    await paperBox.waitFor({ state: "visible", timeout: 8000 });
    const paper = await page.locator("#client-paper").innerText();
    log.customerPaper = paper;
    if (!/7[, ]?200/.test(paper)) throw new Error("客户报价单没有 7200");
    if (/利润|毛利|成本|外包/.test(paper)) throw new Error("客户报价正文含内部字段");
    await paperBox.screenshot({ path: shotPath("customer-export.png") });
    const diagram = await context.newPage();
    await diagram.setViewportSize({ width: 1200, height: 1600 });
    await diagram.goto(pathToFileURL(path.join(outDir, "architecture.svg")).href);
    await diagram.locator("svg").screenshot({ path: shotPath("architecture.png") });
    await diagram.close();
    log.blockedRequests = blocked;
    log.ok = true;
    await fs.writeFile(path.join(logDir, "capture-log.json"), JSON.stringify(log, null, 2));
    console.log(JSON.stringify({ ok: true, repair: log.rounds.map((item) => ({ label: item.label, repairUsed: item.repairUsed })) }));
  } catch (error) {
    log.ok = false;
    log.error = error instanceof Error ? error.message : String(error);
    await page.screenshot({ path: path.join(logDir, "failure.png"), fullPage: false }).catch(() => {});
    await fs.writeFile(path.join(logDir, "capture-log.json"), JSON.stringify(log, null, 2));
    throw error;
  } finally {
    await browser.close();
  }
}

main();
