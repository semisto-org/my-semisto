// Searching (1097) — barre de facettes (filtres outils + tri + plage) : desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 Q=démo bun search_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const Q = process.env.Q || "démo"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/search-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkFacets(page, label) {
  const r = {}
  await page.goto(`${BASE}/search?q=${encodeURIComponent(Q)}`, { waitUntil: "networkidle" })
  r.facets_bar = await has(page.locator("[data-testid=search-facets]"))
  r.all_tools = await has(page.locator("[data-testid=facet-tool-all]"))
  r.facet_count = (await page.locator("[data-testid=facet-tool]").count()) >= 8
  r.sort_bar = await has(page.locator("[data-testid=search-sort]"))

  // Wiring : la facette « Messages » pointe vers ?tool=messages.
  const msg = page.getByRole("link", { name: "Messages", exact: true }).first()
  const href = await msg.getAttribute("href").catch(() => "")
  r.facet_links_to_tool = href.includes("tool=messages")

  // Vue filtrée (chargée directement = déterministe).
  await page.goto(`${BASE}/search?q=${encodeURIComponent(Q)}&tool=messages`, { waitUntil: "networkidle" })
  r.filtered_renders = await has(page.locator("[data-testid=search-facets]"))
  r.filtered_active = await has(page.locator("[data-testid=facet-tool].bg-brand-600"))
  await page.screenshot({ path: `${OUT}/search-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkFacets(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkFacets(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["facets_bar", "all_tools", "facet_count", "sort_bar", "facet_links_to_tool", "filtered_renders", "filtered_active"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: barre de facettes Search OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
