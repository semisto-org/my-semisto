// Bookmarks (1108) — tray My Bookmarks avec retrait ✕. Desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 bun bookmarks_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/bookmarks-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkTray(page, label) {
  const r = {}
  await page.goto(`${BASE}/my/bookmarks`, { waitUntil: "networkidle" })
  r.row = await has(page.locator("[data-testid=bookmark-row]").first())
  const remove = page.locator("[data-testid=bookmark-remove]").first()
  r.remove_button = await has(remove)
  await page.screenshot({ path: `${OUT}/bookmarks-${label}.png`, fullPage: true })
  if (!r.remove_button) { errors.push(`${label}: pas de ✕ retrait`); return r }

  // Retrait : attend la réponse du POST avant de recharger (évite annulation Turbo).
  const before = await page.locator("[data-testid=bookmark-row]").count()
  await Promise.all([
    page.waitForResponse((res) => res.request().method() === "POST" && res.url().includes("/bookmarks")).catch(() => null),
    remove.click(),
  ])
  await page.goto(`${BASE}/my/bookmarks`, { waitUntil: "networkidle" })
  const after = await page.locator("[data-testid=bookmark-row]").count()
  r.removed = after === before - 1
  return r
}

const browser = await chromium.launch()
const results = {}
// NB : un seul bookmark seedé → on teste le retrait sur desktop seulement, puis re-seed implicite non requis.
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkTray(page, "desktop")
  await ctx.close()
}
// Mobile : il reste des bookmarks (on en a seedé plusieurs) → on vérifie la structure row + ✕.
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  await page.goto(`${BASE}/my/bookmarks`, { waitUntil: "networkidle" })
  results.mobile = {
    row: await has(page.locator("[data-testid=bookmark-row]").first()),
    remove_button: await has(page.locator("[data-testid=bookmark-remove]").first())
  }
  await page.screenshot({ path: `${OUT}/bookmarks-mobile.png`, fullPage: true })
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const ok = results.desktop?.row && results.desktop?.remove_button && results.desktop?.removed && results.mobile?.row && results.mobile?.remove_button && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: Bookmarks retrait ✕ OK (desktop) + mobile rend la page" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
