// Templates (1094) — bascule « Marquer comme template » (projet) + section clone (Home). Desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 PROJECT=1 bun templates_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const PROJECT = process.env.PROJECT || "1"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/templates-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkTemplates(page, label) {
  const r = {}
  // Bascule « Marquer comme template » (ou « Template ✓ ») sur la page projet.
  // Elle vit dans un <details> de réglages — on l'ouvre d'abord.
  await page.goto(`${BASE}/projects/${PROJECT}`, { waitUntil: "networkidle" })
  const settings = page.locator("details summary").first()
  if (await has(settings)) { await settings.click().catch(() => {}) }
  r.toggle = await has(page.getByRole("button", { name: /Marquer comme template|Template ✓/ }))
  await page.screenshot({ path: `${OUT}/templates-project-${label}.png`, fullPage: true })

  // Section « Créer depuis un template » sur le Home.
  await page.goto(`${BASE}/`, { waitUntil: "networkidle" })
  r.home_clone = await has(page.getByText("Créer depuis un template"))
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkTemplates(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkTemplates(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["toggle", "home_clone"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: Templates toggle + clone OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
