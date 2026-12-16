// Archive (1133) — bouton Archiver sur le message + vue « Archivés » du projet. Desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 PROJECT=2 MESSAGE=26 bun archive_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const PROJECT = process.env.PROJECT || "2"
const MESSAGE = process.env.MESSAGE || "26"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/archive-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkArchive(page, label) {
  const r = {}
  // Bouton Archiver sur le message.
  await page.goto(`${BASE}/messages/${MESSAGE}`, { waitUntil: "networkidle" })
  r.archive_button = await has(page.locator("[data-testid=message-archive]"))
  // Vue « Archivés » du projet, avec ≥1 élément + restauration.
  await page.goto(`${BASE}/projects/${PROJECT}/archived`, { waitUntil: "networkidle" })
  r.archived_list = await has(page.locator("[data-testid=archived-list]"))
  r.archived_item = await has(page.locator("[data-testid=archived-item]").first())
  r.restore_button = await has(page.locator("[data-testid=archived-restore]").first())
  await page.screenshot({ path: `${OUT}/archive-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkArchive(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkArchive(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["archive_button", "archived_list", "archived_item", "restore_button"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: Archive (bouton + vue archivés) OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
