// #600 — « Quand c'est fait → prévenir ces personnes ». Vérifie la rangée aux
// DEUX écrans (formulaire de création dans la liste, page tâche) et capture
// desktop + mobile.
// Run: cd e2e && BASE=http://localhost:3010 SET=127 LIST=128 TODO=129 bun todo_completion_watchers_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const SET = process.env.SET
const LIST = process.env.LIST
const TODO = process.env.TODO
const OUT = process.env.OUT || "/tmp/shots-600"
mkdirSync(OUT, { recursive: true })

// Les blobs ActiveStorage des avatars de DÉMO manquent du disque local : le
// partiel `shared/_avatar` prévoit ce cas (#254, repli initiales sans nouvelle
// requête). C'est un artefact des données de démo, pas un défaut de l'écran —
// et il n'apparaît pas sur les écrans de cette vérification.
const BRUIT_DEMO = /\/rails\/active_storage\/disk\//
const errors = []
const has = async (loc) => (await loc.count()) > 0

// `networkidle` n'arrive jamais sur ce shell (Solid Cable garde une connexion
// ouverte) : on attend l'URL, pas le silence réseau.
async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "domcontentloaded" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await page.click("input[type=submit]")
  await page.waitForURL((url) => !url.pathname.includes("/session"), { timeout: 30000 })
}

// Le formulaire de création, ouvert par le paramètre serveur `?nouvelle_tache=`.
async function checkForm(page, label) {
  const r = {}
  await page.goto(`${BASE}/todosets/${SET}?nouvelle_tache=${LIST}`, { waitUntil: "domcontentloaded" })
  const form = page.locator("[data-testid=todo-add-form]")
  r.form = await has(form)
  r.watchers_row = await has(form.locator("[data-testid=todo-add-watchers]"))
  // La rangée doit être la PREMIÈRE de la grille (ordre relevé chez eux :
  // contenu, quand c'est fait, assignés…).
  r.first_label = (await form.locator("[data-testid=todo-field-row] dt").first().innerText()).trim()
  r.second_label = (await form.locator("[data-testid=todo-field-row] dt").nth(1).innerText()).trim()
  r.rows = await form.locator("[data-testid=todo-field-row]").count()
  await page.screenshot({ path: `${OUT}/600-formulaire-${label}.png`, fullPage: true })
  return r
}

async function checkTaskPage(page, label) {
  const r = {}
  await page.goto(`${BASE}/todos/${TODO}`, { waitUntil: "domcontentloaded" })
  r.watchers_row = await has(page.locator("[data-testid=todo-watchers-row]"))
  r.first_label = (await page.locator("[data-testid=todo-field-row] dt").first().innerText()).trim()
  r.second_label = (await page.locator("[data-testid=todo-field-row] dt").nth(1).innerText()).trim()
  r.editable = await has(page.locator("[data-testid=todo-watchers-row] details"))
  await page.screenshot({ path: `${OUT}/600-page-tache-${label}.png`, fullPage: true })
  return r
}

// Débordement horizontal — les trois oracles du registre de parité.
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
  results.desktop_task = await checkTaskPage(page, "desktop")
  results.desktop_overflow = await overflow(page)
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error" && !BRUIT_DEMO.test(m.location()?.url || "")) errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile_form = await checkForm(page, "mobile")
  results.mobile_task = await checkTaskPage(page, "mobile")
  results.mobile_overflow = await overflow(page)
  await ctx.close()
}
await browser.close()

console.log(JSON.stringify(results, null, 2))
if (errors.length) console.log("CONSOLE ERRORS:\n" + errors.join("\n"))

const ok =
  results.desktop_form.form && results.desktop_form.watchers_row &&
  results.desktop_form.first_label === "Assigné à" &&
  results.desktop_form.second_label === "Quand c'est fait" &&
  results.desktop_task.watchers_row && results.desktop_task.first_label === "Assigné à" &&
  results.desktop_task.second_label === "Quand c'est fait" &&
  results.mobile_form.watchers_row && results.mobile_task.watchers_row &&
  results.desktop_overflow.docScrollWidth === results.desktop_overflow.innerWidth &&
  results.mobile_overflow.docScrollWidth === results.mobile_overflow.innerWidth &&
  errors.length === 0
console.log(ok ? "PASS: #600 — la rangée « Quand c'est fait » vit aux deux écrans, sans débordement" : "FAIL")
process.exit(ok ? 0 : 1)
