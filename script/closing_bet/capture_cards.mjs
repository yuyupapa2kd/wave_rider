// 웨이브라이더 종가배팅 후보 카드를 카드 단위로 캡처한다 (설치된 Google Chrome 사용).
// 사용: node capture_cards.mjs --date 2026-12-14 --out <폴더> [--preview] [--suffix _미리보기] [--base http://localhost:3000]
import { chromium } from "playwright-core";
import { readFileSync, mkdirSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const option = (name, fallback = undefined) => {
  const index = args.indexOf(`--${name}`);
  return index >= 0 ? args[index + 1] : fallback;
};
const date = option("date");
const out = option("out");
const preview = args.includes("--preview");
const base = option("base", "http://localhost:3000");
const suffix = option("suffix", "");
if (!/^\d{4}-\d{2}-\d{2}$/.test(date || "") || !out) {
  console.error("사용: node capture_cards.mjs --date YYYY-MM-DD --out <폴더> [--preview]");
  process.exit(64);
}

// 관리자 계정은 프로젝트 .env에서만 읽고 출력하지 않는다.
const env = Object.fromEntries(
  readFileSync(resolve(here, "../../.env"), "utf8")
    .split("\n")
    .map((line) => line.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*)\s*$/))
    .filter(Boolean)
    .map(([, key, value]) => [key, value.replace(/^['"]|['"]$/g, "")])
);
const safe = (text) => text.replace(/[\\/:*?"<>|#^\[\]]/g, "").trim();

let exitCode = 1;
const browser = await chromium.launch({ channel: "chrome", headless: true });
try {
  const context = await browser.newContext({ viewport: { width: 720, height: 1400 }, deviceScaleFactor: 2, locale: "ko-KR", colorScheme: "dark" });
  const page = await context.newPage();
  await page.goto(`${base}/session/new`, { waitUntil: "domcontentloaded" });
  await page.fill("input[name=username]", env.ADMIN_USERNAME || "admin");
  await page.fill("input[name=password]", env.ADMIN_PASSWORD || "");
  await Promise.all([page.waitForURL((url) => !url.pathname.startsWith("/session"), { timeout: 15000 }), page.click("input[type=submit]")]);

  const url = `${base}/closing_bet/${date}${preview ? "?preview=1" : ""}`;
  const response = await page.goto(url, { waitUntil: "networkidle" });
  if (!response || !response.ok()) throw new Error(`후보 화면 응답 오류: ${response && response.status()}`);
  const cards = page.locator("[data-cb-card]");
  const count = await cards.count();
  mkdirSync(out, { recursive: true });
  const files = [];
  for (let i = 0; i < count; i += 1) {
    const card = cards.nth(i);
    const ticker = await card.getAttribute("data-cb-card");
    const name = await card.getAttribute("data-cb-name");
    const file = `${date}_${ticker}_${safe(name)}_card${suffix}.png`;
    await card.scrollIntoViewIfNeeded();
    await card.screenshot({ path: join(out, file), animations: "disabled" });
    files.push({ ticker, name, file, path: join(out, file) });
  }
  console.log(JSON.stringify({ date, preview, url, count, files }));
  exitCode = count > 0 ? 0 : 2;
} catch (error) {
  console.error(`캡처 실패: ${error.message}`);
} finally {
  await browser.close();
}
process.exit(exitCode);
