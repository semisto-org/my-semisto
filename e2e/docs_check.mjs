// Docs & Files (1079) — menu « + Nouveau » regroupant les créations : desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 VAULT=74 bun docs_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const VAULT = process.env.VAULT || "74"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/docs-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkNewMenu(page, label) {
  const r = {}
  await page.goto(`${BASE}/vaults/${VAULT}`, { waitUntil: "networkidle" })
  const menu = page.locator("[data-testid=vault-new-menu]")
  r.menu_present = await has(menu)
  if (!r.menu_present) { errors.push(`${label}: pas de menu + Nouveau`); return r }

  // Ouvre le <details> et vérifie le contenu regroupé.
  await menu.locator("summary").click()
  await page.waitForTimeout(150)
  r.new_document = await has(menu.locator("[data-testid=vault-new-document]"))
  r.new_cloud_link = await has(menu.locator("[data-testid=vault-new-cloud-link]"))
  r.upload_form = await has(menu.locator("[data-testid=vault-upload-form]"))
  r.folder_form = await has(menu.locator("[data-testid=vault-folder-form]"))
  await page.screenshot({ path: `${OUT}/docs-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkNewMenu(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkNewMenu(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["menu_present", "new_document", "new_cloud_link", "upload_form", "folder_form"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: menu + Nouveau Docs & Files OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
