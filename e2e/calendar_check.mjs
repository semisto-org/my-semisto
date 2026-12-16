// Calendar / Schedule (1120) — édition + suppression d'un événement : desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 SCHED=75 START=2026-07-15 EV=76 bun calendar_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const SCHED = process.env.SCHED || "75"
const START = process.env.START || "2026-07-15"
const EV = process.env.EV || "76"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/cal-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkEditDelete(page, label) {
  const r = {}
  await page.goto(`${BASE}/schedules/${SCHED}?start=${START}`, { waitUntil: "networkidle" })

  // Le calendrier expose Modifier + Supprimer par événement.
  const editLink = page.locator("[data-testid=schedule-entry-edit]").first()
  r.edit_link = await has(editLink)
  r.delete_btn = await has(page.locator("[data-testid=schedule-entry-delete]").first())
  r.edit_href_ok = (await editLink.getAttribute("href").catch(() => "")) === `/schedule_entries/${EV}/edit`
  await page.screenshot({ path: `${OUT}/cal-${label}.png`, fullPage: true })

  // Page d'édition (chargée directement = déterministe), préremplie + form présent.
  await page.goto(`${BASE}/schedule_entries/${EV}/edit`, { waitUntil: "networkidle" })
  r.edit_form = await has(page.locator("[data-testid=schedule-entry-edit-form]"))
  const titleVal = await page.locator('input[name="schedule_entry[title]"]').inputValue().catch(() => "")
  r.prefilled = titleVal.length > 0
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkEditDelete(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkEditDelete(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["edit_link", "delete_btn", "edit_href_ok", "edit_form", "prefilled"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: Calendar édition/suppression OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
