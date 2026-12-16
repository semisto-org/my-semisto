// Subscribing (1085) — liste des souscripteurs déployable depuis le compteur. Desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 MESSAGE=86 bun subscribers_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const MESSAGE = process.env.MESSAGE || "86"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/subs-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkSubscribers(page, label) {
  const r = {}
  await page.goto(`${BASE}/messages/${MESSAGE}`, { waitUntil: "networkidle" })
  const details = page.locator("[data-testid=subscribers]")
  r.details = await has(details)
  if (!r.details) { errors.push(`${label}: pas de bloc souscripteurs`); return r }
  await details.locator("summary").click()
  await page.waitForTimeout(120)
  r.subscribers = (await details.locator("[data-testid=subscriber]").count()) >= 2
  await page.screenshot({ path: `${OUT}/subs-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkSubscribers(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkSubscribers(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["details", "subscribers"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: liste souscripteurs OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
