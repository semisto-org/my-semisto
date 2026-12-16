// Message Board (1075) — filtre par catégorie : desktop + mobile.
// Pré-requis : app sur BASE + login de seed + un board avec messages catégorisés (BOARD=<id>).
// Run: cd e2e && BASE=http://localhost:3010 BOARD=57 bun message_board_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const BOARD = process.env.BOARD || "57"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/mb-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkFilter(page, label) {
  const r = {}
  await page.goto(`${BASE}/message_boards/${BOARD}`, { waitUntil: "networkidle" })

  r.filter_row = await has(page.locator("[data-testid=mb-category-filter]"))
  r.all_pill = await has(page.locator("[data-testid=mb-cat-all]"))
  r.cat_pills = (await page.locator("[data-testid=mb-cat]").count()) >= 2
  r.both_visible_unfiltered =
    (await has(page.getByText("Message DemoCat"))) && (await has(page.getByText("Message AutreCat")))

  // La pill « DemoCat » pointe vers l'URL filtrée (cible du clic).
  const demoPill = page.getByRole("link", { name: "DemoCat", exact: true }).first()
  r.pill_links_to_filter = (await demoPill.getAttribute("href").catch(() => "")) === `/message_boards/${BOARD}?category=DemoCat`
  await page.screenshot({ path: `${OUT}/mb-${label}.png`, fullPage: true })

  // Vue filtrée (chargée directement = déterministe, sans flakiness Turbo).
  await page.goto(`${BASE}/message_boards/${BOARD}?category=DemoCat`, { waitUntil: "networkidle" })
  r.filtered_shows_match = await has(page.getByText("Message DemoCat"))
  r.filtered_hides_other = !(await has(page.getByText("Message AutreCat")))
  r.active_pill = await has(page.locator("[data-testid=mb-cat].bg-brand-600"))
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkFilter(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkFilter(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["filter_row", "all_pill", "cat_pills", "both_visible_unfiltered", "pill_links_to_filter", "filtered_shows_match", "filtered_hides_other", "active_pill"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: filtre catégorie Message Board OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
