// Timesheets (1163) — lien d'export CSV sur « Mes timesheets ». Desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 bun timesheets_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/timesheets-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkCsv(page, label) {
  const r = {}
  await page.goto(`${BASE}/my/timesheets`, { waitUntil: "networkidle" })
  const link = page.locator("[data-testid=timesheets-csv]")
  r.link = await has(link)
  r.href_csv = ((await link.getAttribute("href").catch(() => "")) || "").includes(".csv")
  await page.screenshot({ path: `${OUT}/timesheets-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkCsv(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkCsv(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["link", "href_csv"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: export CSV timesheets OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
