// Check-ins (1051) — stop-asking : « Ne plus me poser » ↔ « Me la reposer ». Desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 QUESTION=79 bun checkins_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const QUESTION = process.env.QUESTION || "79"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/checkins-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkStopAsking(page, label) {
  const r = {}
  await page.goto(`${BASE}/questions/${QUESTION}`, { waitUntil: "networkidle" })

  const stop = page.locator("[data-testid=checkin-stop-asking]")
  r.stop_button = await has(stop)
  if (!r.stop_button) { errors.push(`${label}: pas de bouton stop-asking`); return r }

  // Opt-out : attend la réponse du POST avant de recharger (évite l'annulation Turbo).
  await Promise.all([
    page.waitForResponse((res) => res.request().method() === "POST" && res.url().includes("/optout")).catch(() => null),
    stop.locator("..").locator("button, input[type=submit]").first().click(),
  ])
  await page.goto(`${BASE}/questions/${QUESTION}`, { waitUntil: "networkidle" })
  r.resume_button = await has(page.locator("[data-testid=checkin-resume]"))
  await page.screenshot({ path: `${OUT}/checkins-${label}.png`, fullPage: true })

  // Reprendre (nettoyage + vérifie le retour à l'état initial).
  const resume = page.locator("[data-testid=checkin-resume]")
  if (await has(resume)) {
    await Promise.all([
      page.waitForResponse((res) => res.url().includes("/optout")).catch(() => null),
      resume.click(),
    ])
    await page.goto(`${BASE}/questions/${QUESTION}`, { waitUntil: "networkidle" })
    r.back_to_stop = await has(page.locator("[data-testid=checkin-stop-asking]"))
  }
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkStopAsking(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkStopAsking(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["stop_button", "resume_button", "back_to_stop"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: Check-ins stop-asking OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
