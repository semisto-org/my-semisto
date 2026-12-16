// References (1096) — « Copier le lien » sur le message (clipboard). Desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 MESSAGE=26 bun copy_link_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const MESSAGE = process.env.MESSAGE || "26"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/copylink-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkCopy(page, label) {
  const r = {}
  await page.goto(`${BASE}/messages/${MESSAGE}`, { waitUntil: "networkidle" })
  const wrap = page.locator("[data-testid=copy-link]")
  r.button = await has(page.locator("[data-testid=copy-link-btn]"))
  if (!r.button) { errors.push(`${label}: pas de bouton copy-link`); return r }
  // La source porte une URL de message.
  const src = await wrap.locator("[data-clipboard-target=source]").inputValue().catch(() => "")
  r.source_url = src.includes("/messages/")
  // Clic → le label passe à « Copié ✓ ».
  await page.locator("[data-testid=copy-link-btn]").click()
  await page.waitForTimeout(200)
  const txt = (await wrap.locator("[data-clipboard-target=label]").textContent().catch(() => "")) || ""
  r.copied_flash = txt.includes("Copié")
  await page.screenshot({ path: `${OUT}/copylink-${label}.png`, fullPage: false })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2, permissions: ["clipboard-write"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkCopy(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"], permissions: ["clipboard-write"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkCopy(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["button", "source_url", "copied_flash"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: Copier le lien OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
