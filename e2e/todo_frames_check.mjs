// TF-a (boucle Turbo Frames) — LA preuve que l'intégration ne peut pas donner :
// les gestes de ligne s'exécutent SANS navigation. L'URL ne change pas, l'écran
// ne bouge pas — leur remote (VISUAL-SPEC §17), obtenu par cadres.
// Run: cd e2e && BASE=http://localhost:3200 SET=219 LIST=220 TODO=223 bun todo_frames_check.mjs
import { chromium } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const SET = process.env.SET
const LIST = process.env.LIST
const TODO = process.env.TODO
const OUT = process.env.OUT || "/tmp/shots-tf"
mkdirSync(OUT, { recursive: true })

const BRUIT_DEMO = /\/rails\/active_storage\/disk\//
const errors = []

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "domcontentloaded" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await page.click("input[type=submit]")
  await page.waitForURL((url) => !url.pathname.includes("/session"), { timeout: 30000 })
}

// Le cœur du contrôle : après chaque geste, l'URL n'a PAS bougé.
async function editInPlace(page, pageUrl, label) {
  const r = {}
  await page.goto(`${BASE}${pageUrl}`, { waitUntil: "domcontentloaded" })
  const url0 = page.url()
  const frame = page.locator(`#todo_line_${TODO}`)

  await frame.locator("[data-testid=todo-line-menu]").first().click()
  await frame.locator("[data-testid=todo-line-edit]").click()
  await frame.locator("[data-testid=todo-edit-form]").waitFor({ timeout: 10000 })
  r.edit_opened_in_place = page.url() === url0
  await page.screenshot({ path: `${OUT}/tf-edition-en-place-${label}.png`, fullPage: false })

  await frame.locator("[data-testid=todo-edit-cancel]").click()
  await frame.locator("li.todo-line").waitFor({ timeout: 10000 })
  r.cancel_restored_in_place = page.url() === url0
  return r
}

async function trashCardInPlace(page, label) {
  const r = {}
  await page.goto(`${BASE}/todosets/${SET}`, { waitUntil: "domcontentloaded" })
  const url0 = page.url()
  const frame = page.locator(`#todo_line_${TODO}`)
  await frame.locator("[data-testid=todo-line-menu]").first().click()
  await frame.locator("[data-testid=todo-line-trash]").click()
  await frame.locator("[data-testid=todo-trash-card]").waitFor({ timeout: 10000 })
  r.card_opened_in_place = page.url() === url0
  // L'aplat tenu (finitions) se voit ici menu fermé, carte ouverte — capture.
  await page.screenshot({ path: `${OUT}/tf-corbeille-en-place-${label}.png`, fullPage: false })
  await frame.locator("[data-testid=todo-trash-cancel]").click()
  await frame.locator("li.todo-line").waitFor({ timeout: 10000 })
  r.cancel_restored = page.url() === url0
  return r
}

async function toggleInPlace(page) {
  const r = {}
  await page.goto(`${BASE}/todosets/${SET}`, { waitUntil: "domcontentloaded" })
  const url0 = page.url()
  const frame = page.locator(`#todo_line_${TODO}`)
  const box = frame.locator("li.todo-line form button span").first()
  const before = await box.getAttribute("class")
  await box.click()
  // La ligne revient à jour DANS le cadre — on attend le changement d'état.
  await page.waitForFunction(
    ([id, cls]) => {
      const el = document.querySelector(`#todo_line_${id} li form button span`)
      return el && el.getAttribute("class") !== cls
    },
    [TODO, before],
    { timeout: 10000 }
  )
  r.toggled_in_place = page.url() === url0
  // On REMET l'état d'origine (données de démo partagées).
  const box2 = frame.locator("li.todo-line form button span").first()
  const mid = await box2.getAttribute("class")
  await box2.click()
  await page.waitForFunction(
    ([id, cls]) => {
      const el = document.querySelector(`#todo_line_${id} li form button span`)
      return el && el.getAttribute("class") !== cls
    },
    [TODO, mid],
    { timeout: 10000 }
  )
  r.restored = true
  return r
}

// TF-b — le cycle complet sur une tâche JETABLE : créée par l'écran, envoyée à
// la corbeille par sa carte — la ligne DISPARAÎT en place, l'URL n'a pas bougé.
async function trashRemovesInPlace(page) {
  const r = {}
  await page.goto(`${BASE}/todosets/${SET}`, { waitUntil: "domcontentloaded" })
  await page.locator("summary", { hasText: "Ajouter une tâche" }).first().click()
  const titre = `Sonde TF-b ${Date.now()}`
  await page.locator("[data-testid=todo-add-title]").fill(titre)
  await page.locator("[data-testid=todo-add-submit]").click()
  const ligne = page.locator("li.todo-line", { hasText: titre })
  await ligne.waitFor({ timeout: 15000 })

  const url0 = page.url()
  const frameId = await ligne.evaluate((li) => li.closest("turbo-frame").id)
  await ligne.locator("[data-testid=todo-line-menu]").click()
  await ligne.locator("[data-testid=todo-line-trash]").click()
  await page.locator(`#${frameId} [data-testid=todo-trash-card]`).waitFor({ timeout: 10000 })
  await page.locator(`#${frameId} [data-testid=todo-trash-submit]`).click()
  await page.waitForFunction((id) => !document.getElementById(id), frameId, { timeout: 10000 })
  r.line_removed_in_place = page.url() === url0
  return r
}

// TF-c — le BLOC de liste : rename ouvert/annulé en place ; « Insérer une
// tâche » (en tête) fait NAÎTRE la ligne en place — la soumission vise le
// cadre du bloc, la réponse le re-rend avec la nouvelle ligne dedans. La
// tâche jetable repart par sa carte corbeille, en place aussi.
async function listBlockInPlace(page) {
  const r = {}
  await page.goto(`${BASE}/todosets/${SET}`, { waitUntil: "domcontentloaded" })
  const url0 = page.url()
  const bloc = page.locator(`#todolist_${LIST}`)

  await bloc.locator("[data-testid=todolist-menu]").click()
  await bloc.locator("[data-testid=todolist-menu-edit]").click()
  await bloc.locator("[data-testid=todolist-edit-form]").waitFor({ timeout: 10000 })
  r.rename_opened_in_place = page.url() === url0
  await bloc.locator("[data-testid=todolist-edit-cancel]").click()
  await bloc.locator("h2").first().waitFor({ timeout: 10000 })
  r.rename_cancelled_in_place = page.url() === url0

  await bloc.locator("[data-testid=todolist-menu]").click()
  await bloc.locator("[data-testid=todolist-menu-insert]").click()
  await bloc.locator("[data-testid=todo-insert-form]").waitFor({ timeout: 10000 })
  const titre = `Sonde TF-c ${Date.now()}`
  await bloc.locator("[data-testid=todo-insert-title]").fill(titre)
  await bloc.locator("[data-testid=todo-insert-submit]").click()
  const ligne = bloc.locator("li.todo-line", { hasText: titre })
  await ligne.waitFor({ timeout: 15000 })
  r.insert_born_in_place = page.url() === url0

  const frameId = await ligne.evaluate((li) => li.closest("turbo-frame").id)
  await ligne.locator("[data-testid=todo-line-menu]").click()
  await ligne.locator("[data-testid=todo-line-trash]").click()
  await page.locator(`#${frameId} [data-testid=todo-trash-card]`).waitFor({ timeout: 10000 })
  await page.locator(`#${frameId} [data-testid=todo-trash-submit]`).click()
  await page.waitForFunction((id) => !document.getElementById(id), frameId, { timeout: 10000 })
  r.cleanup_removed_in_place = page.url() === url0
  return r
}

const browser = await chromium.launch()
const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 })
const page = await ctx.newPage()
page.on("console", (m) => { if (m.type() === "error" && !BRUIT_DEMO.test(m.location()?.url || "")) errors.push("console: " + m.text()) })
await login(page)

const results = {}
results.todoset = await editInPlace(page, `/todosets/${SET}`, "todoset")
results.todolist = await editInPlace(page, `/todolists/${LIST}`, "todolist")
results.trash_card = await trashCardInPlace(page, "todoset")
results.toggle = await toggleInPlace(page)
results.trash_remove = await trashRemovesInPlace(page)
results.list_block = await listBlockInPlace(page)
await ctx.close()
await browser.close()

console.log(JSON.stringify(results, null, 2))
if (errors.length) console.log("CONSOLE ERRORS:\n" + errors.join("\n"))

const ok =
  results.todoset.edit_opened_in_place && results.todoset.cancel_restored_in_place &&
  results.todolist.edit_opened_in_place && results.todolist.cancel_restored_in_place &&
  results.trash_card.card_opened_in_place && results.trash_card.cancel_restored &&
  results.toggle.toggled_in_place && results.toggle.restored &&
  results.trash_remove.line_removed_in_place &&
  results.list_block.rename_opened_in_place && results.list_block.rename_cancelled_in_place &&
  results.list_block.insert_born_in_place && results.list_block.cleanup_removed_in_place &&
  errors.length === 0
console.log(ok ? "PASS: TF-a/b/c — gestes de ligne, fin de vie et bloc de liste s'exécutent EN PLACE, l'URL ne bouge jamais" : "FAIL")
process.exit(ok ? 0 : 1)
