// Chat / Campfire (1052) — ••• menu modifier/supprimer ses lignes : desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 CHAT=77 LINE=2 bun chat_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const CHAT = process.env.CHAT || "77"
const LINE = process.env.LINE || "2"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/chat-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkLineMenu(page, label) {
  const r = {}
  await page.goto(`${BASE}/campfires/${CHAT}`, { waitUntil: "networkidle" })

  const menu = page.locator("[data-testid=campfire-line-menu]").first()
  r.menu_present = await has(menu)
  if (!r.menu_present) { errors.push(`${label}: pas de menu ••• sur sa ligne`); return r }

  await menu.locator("summary").click()
  await page.waitForTimeout(120)
  r.edit_form = await has(menu.locator("[data-testid=campfire-line-edit-form]"))
  r.delete_btn = await has(menu.locator("[data-testid=campfire-line-delete]"))
  // l'édition est préremplie avec le corps de la ligne
  const val = await menu.locator('input[name="campfire_line[body]"]').inputValue().catch(() => "")
  r.edit_prefilled = val.length > 0
  await page.screenshot({ path: `${OUT}/chat-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkLineMenu(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkLineMenu(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["menu_present", "edit_form", "delete_btn", "edit_prefilled"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: Chat ••• modifier/supprimer OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
