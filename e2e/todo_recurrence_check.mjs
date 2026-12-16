// #601 — « Répéter ». Vérifie la rangée gated par l'échéance au formulaire de
// création, l'insigne ↻ de la série et le marqueur de l'occurrence dans la
// liste, et la page de la série (règle + occurrences). Desktop + mobile.
// Run: cd e2e && BASE=http://127.0.0.1:4611 SET=127 LIST=128 SERIES=217 bun todo_recurrence_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const SET = process.env.SET
const LIST = process.env.LIST
const SERIES = process.env.SERIES
const OUT = process.env.OUT || "/tmp/shots-601"
mkdirSync(OUT, { recursive: true })

// Cf. `todo_completion_watchers_check.mjs` — les blobs des avatars de démo
// manquent du disque local ; `shared/_avatar` prévoit ce repli (#254).
const BRUIT_DEMO = /\/rails\/active_storage\/disk\//
const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "domcontentloaded" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await page.click("input[type=submit]")
  await page.waitForURL((url) => !url.pathname.includes("/session"), { timeout: 30000 })
}

// La rangée « Répéter » est rendue `hidden` par le SERVEUR quand il n'y a pas
// d'échéance, puis révélée par le contrôleur Stimulus dès qu'on pose une date.
// C'est ce comportement-là qu'on veut voir, pas seulement le markup.
async function checkForm(page, label) {
  const r = {}
  await page.goto(`${BASE}/todosets/${SET}?nouvelle_tache=${LIST}`, { waitUntil: "domcontentloaded" })
  const form = page.locator("[data-testid=todo-add-form]")
  const row = form.locator("[data-testid=todo-add-repeat-row]")
  r.row_present = await has(row)
  r.hidden_without_due = await row.isHidden()

  await form.locator("[data-testid=todo-add-due]").fill("2026-09-01")
  await page.waitForTimeout(300)
  r.revealed_with_due = await row.isVisible()
  await form.locator("[data-testid=todo-add-repeat]").selectOption("weekly")
  await page.screenshot({ path: `${OUT}/601-formulaire-${label}.png`, fullPage: true })

  // Effacer la date referme la rangée et annule la règle : un champ qui ne peut
  // pas tenir sa promesse ne doit pas rester sélectionné.
  await form.locator("[data-testid=todo-add-due]").fill("")
  await page.waitForTimeout(300)
  r.hidden_again = await row.isHidden()
  r.rule_reset = await form.locator("[data-testid=todo-add-repeat]").inputValue()
  return r
}

async function checkList(page, label) {
  const r = {}
  await page.goto(`${BASE}/todosets/${SET}`, { waitUntil: "domcontentloaded" })
  r.series_badge = await has(page.locator("[data-testid=todo-series-badge]"))
  r.instance_badge = await has(page.locator("[data-testid=todo-instance-badge]"))
  await page.screenshot({ path: `${OUT}/601-liste-${label}.png`, fullPage: true })
  return r
}

async function checkSeriesPage(page, label) {
  const r = {}
  await page.goto(`${BASE}/todos/${SERIES}`, { waitUntil: "domcontentloaded" })
  r.repeat_row = await has(page.locator("[data-testid=todo-repeat-row]"))
  r.instances = await has(page.locator("[data-testid=todo-series-instances]"))
  r.rule = await page.locator("[data-testid=todo-repeat]").inputValue()
  await page.screenshot({ path: `${OUT}/601-page-serie-${label}.png`, fullPage: true })
  return r
}

async function overflow(page) {
  return page.evaluate(() => ({
    innerWidth: window.innerWidth,
    docScrollWidth: document.documentElement.scrollWidth,
    scrollX: window.scrollX
  }))
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error" && !BRUIT_DEMO.test(m.location()?.url || "")) errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop_form = await checkForm(page, "desktop")
  results.desktop_list = await checkList(page, "desktop")
  results.desktop_series = await checkSeriesPage(page, "desktop")
  results.desktop_overflow = await overflow(page)
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error" && !BRUIT_DEMO.test(m.location()?.url || "")) errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile_form = await checkForm(page, "mobile")
  results.mobile_list = await checkList(page, "mobile")
  results.mobile_series = await checkSeriesPage(page, "mobile")
  results.mobile_overflow = await overflow(page)
  await ctx.close()
}
await browser.close()

console.log(JSON.stringify(results, null, 2))
if (errors.length) console.log("CONSOLE ERRORS:\n" + errors.join("\n"))

const formOk = (f) => f.row_present && f.hidden_without_due && f.revealed_with_due && f.hidden_again && f.rule_reset === "none"
const ok =
  formOk(results.desktop_form) && formOk(results.mobile_form) &&
  results.desktop_list.series_badge && results.desktop_list.instance_badge &&
  results.mobile_list.series_badge && results.mobile_list.instance_badge &&
  results.desktop_series.repeat_row && results.desktop_series.instances && results.desktop_series.rule === "weekly" &&
  results.mobile_series.repeat_row && results.mobile_series.instances &&
  results.desktop_overflow.docScrollWidth === results.desktop_overflow.innerWidth &&
  results.mobile_overflow.docScrollWidth === results.mobile_overflow.innerWidth &&
  errors.length === 0
console.log(ok ? "PASS: #601 — la rangée « Répéter » suit l'échéance, la série ↻ et ses occurrences se lisent" : "FAIL")
process.exit(ok ? 0 : 1)
