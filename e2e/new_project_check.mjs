// Creating a project (1176) — picker d'outils à la création. Desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 bun new_project_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/newproj-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkPicker(page, label) {
  const r = {}
  await page.goto(`${BASE}/projects/new`, { waitUntil: "networkidle" })
  r.picker = await has(page.locator("[data-testid=project-tools-picker]"))
  r.tool_count = (await page.locator('[data-testid^="project-tool-"]').count()) >= 7
  // pré-coché par défaut
  const mb = page.locator("[data-testid=project-tool-message_board]")
  r.checked_by_default = await mb.isChecked().catch(() => false)
  await page.screenshot({ path: `${OUT}/newproj-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkPicker(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkPicker(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["picker", "tool_count", "checked_by_default"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: picker d'outils à la création OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
