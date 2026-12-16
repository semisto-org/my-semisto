// Sidebar « Hey! » (1150) — agencement golden : panneau slide-in, Shhh EN BAS sous le
// Filter, fermeture ✕. Desktop + mobile. Run: cd e2e && BASE=http://localhost:3010 bun sidebar_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/sidebar-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkSidebar(page, label) {
  const r = {}
  await page.goto(`${BASE}/`, { waitUntil: "networkidle" })

  // Ouvre l'overlay (Shift+S → event custom écouté par le controller).
  await page.keyboard.press("Shift+S")
  const panel = page.locator("[data-testid=notifications-sidebar]")
  await panel.waitFor({ state: "visible", timeout: 5000 }).catch(() => {})
  r.panel_open = await panel.isVisible().catch(() => false)
  if (!r.panel_open) { errors.push(`${label}: le panneau ne s'ouvre pas`); return r }

  const filter = page.locator("[data-testid=notif-filter]")
  const silence = page.locator("[data-testid=notif-silence], [data-testid=notif-unsilence]").first()
  r.filter_present = await has(filter)
  r.silence_present = await has(silence)

  // Parité golden : « Shhh… » est une rangée EN BAS, sous le champ Filter.
  if (r.filter_present && r.silence_present) {
    const fb = await filter.boundingBox()
    const sb = await silence.boundingBox()
    r.silence_below_filter = !!(fb && sb && sb.y > fb.y)
  }
  await page.screenshot({ path: `${OUT}/sidebar-${label}.png`, fullPage: false })

  // Fermeture via le ✕ du bas.
  await panel.getByRole("button", { name: "Fermer" }).last().click()
  await panel.waitFor({ state: "hidden", timeout: 4000 }).catch(() => {})
  r.closes = !(await panel.isVisible().catch(() => true))
  return r
}

const browser = await chromium.launch()
const results = {}

{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkSidebar(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkSidebar(page, "mobile")
  await ctx.close()
}

await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["panel_open", "filter_present", "silence_present", "silence_below_filter", "closes"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: sidebar Hey! agencement OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
