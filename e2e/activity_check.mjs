// Activity (1160) — groupement par jour + filtre par projet : desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 PROJECT=1 bun activity_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const PROJECT = process.env.PROJECT || "1"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/activity-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkActivity(page, label) {
  const r = {}
  await page.goto(`${BASE}/activity`, { waitUntil: "networkidle" })
  r.day_group = await has(page.locator("[data-testid=activity-day]").first())
  r.project_filter = await has(page.locator("[data-testid=activity-project-filter]"))
  // options du filtre (Tous + au moins un projet)
  r.filter_has_options = (await page.locator("[data-testid=activity-project-filter] option").count()) >= 2
  await page.screenshot({ path: `${OUT}/activity-${label}.png`, fullPage: true })

  // Vue filtrée (chargée directement = déterministe) : la page rend toujours le filtre.
  await page.goto(`${BASE}/activity?project_id=${PROJECT}`, { waitUntil: "networkidle" })
  r.filtered_renders = await has(page.locator("[data-testid=activity-project-filter]"))
  // l'option du projet filtré est bien sélectionnée
  const selected = await page.locator("[data-testid=activity-project-filter]").inputValue().catch(() => "")
  r.filter_selected = selected === String(PROJECT)
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkActivity(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkActivity(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["day_group", "project_filter", "filter_has_options", "filtered_renders", "filter_selected"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: Activity groupement+filtre OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
