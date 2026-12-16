// Home screen (1159) — favoris de projets : desktop + mobile.
// Pré-requis : app sur localhost:3000 + login de seed.
// Run: cd e2e && bun home_favorites_check.mjs
//      override : BASE=… EMAIL=… PASSWORD=… bun home_favorites_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/home-fav-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

const favorisHeader = (page) => page.getByText("Favoris", { exact: true })
const removeBtn = (page) => page.getByRole("button", { name: "Retirer des favoris" }).first()

// Retire tout favori restant (borné, résilient au bouton transitoirement
// désactivé par Turbo pendant la soumission). Best-effort.
async function clearFavorites(page) {
  for (let i = 0; i < 6; i++) {
    const btn = removeBtn(page)
    if (!(await has(btn))) break
    try {
      await btn.click({ timeout: 4000 })
      await page.waitForLoadState("networkidle")
      await page.waitForTimeout(200)
    } catch {
      await page.waitForTimeout(300)
    }
  }
}

// Un passage = épingler le 1er projet, vérifier la section Favoris, puis dépingler.
async function checkFavorites(page, label) {
  const r = {}
  await page.goto(`${BASE}/`, { waitUntil: "networkidle" })
  await clearFavorites(page)

  const star = page.getByRole("button", { name: "Ajouter aux favoris" }).first()
  r.star_button_present = await has(star)
  if (!r.star_button_present) { errors.push(`${label}: aucun bouton « Ajouter aux favoris »`); return r }

  await star.click()
  // Le redirect Turbo re-rend le Home ; on attend que l'état épinglé apparaisse.
  await favorisHeader(page).waitFor({ state: "visible", timeout: 8000 }).catch(() => {})

  r.favoris_section = await has(favorisHeader(page))
  r.unstar_button = await has(removeBtn(page))
  await page.screenshot({ path: `${OUT}/home-fav-${label}.png`, fullPage: true })

  await clearFavorites(page)
  r.unpinned = !(await has(favorisHeader(page)))
  return r
}

const browser = await chromium.launch()
const results = {}

// -------- DESKTOP --------
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkFavorites(page, "desktop")
  await ctx.close()
}

// -------- MOBILE (iPhone) --------
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkFavorites(page, "mobile")
  await ctx.close()
}

await browser.close()

console.log(JSON.stringify(results, null, 2))
const flat = { ...results.desktop, ...results.mobile }
const required = ["star_button_present", "favoris_section", "unstar_button", "unpinned"]
const ok = ["desktop", "mobile"].every((d) => required.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: favoris Home OK desktop + mobile" : "FAIL: voir résultats ci-dessus")
process.exit(ok ? 0 : 1)
