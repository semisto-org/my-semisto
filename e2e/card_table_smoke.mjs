// Card Table (1063) — smoke écran : colonnes par défaut + affordances (add card, menu colonne).
// Gate 1 fonctionnel déjà couvert par 42 tests Rails ; ce smoke confirme le rendu desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 TABLE=68 bun card_table_smoke.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const TABLE = process.env.TABLE || "68"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/ct-smoke"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function smoke(page, label) {
  const r = {}
  await page.goto(`${BASE}/card_tables/${TABLE}`, { waitUntil: "networkidle" })
  r.triage_column = await has(page.getByText("Triage", { exact: false }))
  r.add_card = await has(page.getByRole("link", { name: /Ajouter une carte/ }).first())
  r.column_menu = (await page.locator("details summary").filter({ hasText: "•••" }).count()) > 0
  await page.screenshot({ path: `${OUT}/ct-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await smoke(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await smoke(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["triage_column", "add_card", "column_menu"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: Card Table écran OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
