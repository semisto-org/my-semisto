// My Bar (1149) — menu avatar « Mon compte » : desktop + mobile + raccourci ⇧T.
// Pré-requis : app sur BASE + login de seed. Run: cd e2e && BASE=http://localhost:3010 bun my_bar_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/my-bar-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkAvatarMenu(page, label) {
  const r = {}
  await page.goto(`${BASE}/`, { waitUntil: "networkidle" })

  const summary = page.locator("footer details summary").first()
  r.avatar_summary = await has(summary)
  if (!r.avatar_summary) { errors.push(`${label}: pas de summary avatar dans le My Bar`); return r }

  await summary.click()
  await page.getByText("Mon compte", { exact: true }).waitFor({ state: "visible", timeout: 5000 }).catch(() => {})
  r.menu_header = await has(page.getByText("Mon compte", { exact: true }))
  r.menu_profile = await has(page.getByRole("link", { name: "Mon profil" }))
  r.menu_settings = await has(page.getByRole("link", { name: "Compte & réglages" }))
  r.menu_logout = await has(page.getByRole("button", { name: "Se déconnecter" }))
  await page.screenshot({ path: `${OUT}/my-bar-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}

// -------- DESKTOP (+ raccourci ⇧T) --------
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkAvatarMenu(page, "desktop")

  // Raccourci ⇧T → /my/tasks (1149 / art. 1131).
  await page.goto(`${BASE}/`, { waitUntil: "networkidle" })
  await page.keyboard.press("Shift+T")
  await page.waitForURL("**/my/tasks", { timeout: 5000 }).catch(() => {})
  results.desktop.shortcut_tasks = page.url().includes("/my/tasks")
  await ctx.close()
}

// -------- MOBILE --------
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkAvatarMenu(page, "mobile")
  await ctx.close()
}

await browser.close()
console.log(JSON.stringify(results, null, 2))

const menuKeys = ["avatar_summary", "menu_header", "menu_profile", "menu_settings", "menu_logout"]
const ok =
  menuKeys.every((k) => results.desktop?.[k] && results.mobile?.[k]) &&
  results.desktop?.shortcut_tasks &&
  errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: My Bar menu avatar OK desktop + mobile + raccourci ⇧T" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
