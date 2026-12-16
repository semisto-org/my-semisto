// ISC-129 — la pause « En pause » est un vrai séparateur qui ACCEPTE les cartes.
//
// Ce que ce check prouve, et que ni Minitest ni Selenium ne savent prouver ici :
// le glisser-déposer HTML5 réel. Il exerce les quatre critères de l'issue #423 —
// le filet est DANS la colonne, une carte lâchée sous le filet passe en pause et
// y reste après rechargement, une carte lâchée au-dessus en sort.
//
// Fixture attendue dans la base de dev : une colonne de travail avec la pause
// activée, deux cartes actives et une carte en pause.
// Run: cd e2e && QA_TABLE=/card_tables/98 QA_COLUMN=100 BASE=http://127.0.0.1:4611 bun card_table_on_hold_check.mjs
import { chromium } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const TABLE = process.env.QA_TABLE || "/card_tables/98"
const COLUMN = process.env.QA_COLUMN || "100"
const OUT = process.env.OUT || "/tmp/onhold-shots"
const EMAIL = process.env.QA_EMAIL || "demo@terranova.test"
const PASSWORD = process.env.QA_PASSWORD || "password-demo-123"
mkdirSync(OUT, { recursive: true })

const results = []
const check = (name, ok) => { results.push([ name, ok ]); console.log(`${ok ? "PASS" : "FAIL"}: ${name}`) }

const browser = await chromium.launch()
const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
const page = await ctx.newPage()

await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
await page.fill('input[name="email_address"]', EMAIL)
await page.fill('input[name="password"]', PASSWORD)
await Promise.all([ page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]") ])

const column = page.locator(`[data-column-id="${COLUMN}"]`)
const hold = column.locator("[data-card-drag-hold]")
const active = column.locator("[data-card-drag-cards]")
const card = (title) => column.locator('[data-card-drag-target="card"]').filter({ hasText: title }).first()

// Un lâcher soumet un formulaire → Turbo revisite le tableau : on ATTEND que la
// carte apparaisse dans la région visée, plutôt que de sonder trop tôt.
const appears = async (locator) => {
  try { await locator.first().waitFor({ state: "attached", timeout: 10_000 }); return true } catch { return false }
}
const paused = (title) => appears(hold.locator('[data-card-drag-target="card"]').filter({ hasText: title }))
const activeAbove = (title) => appears(active.locator('[data-card-drag-target="card"]').filter({ hasText: title }))

const board = async () => { await page.goto(`${BASE}${TABLE}`, { waitUntil: "networkidle" }) }

await board()

// ---- Critère : le filet est un séparateur DANS la colonne ------------------
check("le filet titré vit dans la colonne", await hold.locator("[data-card-drag-separator]").count() === 1)
check("le filet porte le titre « En pause »", (await hold.innerText()).toUpperCase().includes("EN PAUSE"))
check("la colonne porte aussi la région des cartes actives", await active.count() === 1)
await page.screenshot({ path: `${OUT}/onhold-separator.png`, fullPage: true })

// ---- Critère : une carte glissée SOUS le filet passe en pause --------------
check("« Élaguer les noisetiers » démarre active", await activeAbove("Élaguer les noisetiers"))
await card("Élaguer les noisetiers").dragTo(hold.locator('[data-card-drag-target="card"]').first())
check("après le lâcher sous le filet, la carte est en pause", await paused("Élaguer les noisetiers"))

await board() // rechargement : la pause a-t-elle persisté ?
check("après rechargement, elle est toujours en pause", await paused("Élaguer les noisetiers"))
await page.screenshot({ path: `${OUT}/onhold-dropped.png`, fullPage: true })

// ---- Critère : une carte glissée AU-DESSUS du filet sort de la pause -------
await card("Élaguer les noisetiers").dragTo(active)
check("après le lâcher au-dessus du filet, la pause est levée", await activeAbove("Élaguer les noisetiers"))
await board()
check("après rechargement, elle est toujours active", await activeAbove("Élaguer les noisetiers"))

// ---- Critère : l'état vide de la pause -------------------------------------
await card("Attendre la livraison").dragTo(active)
check("la dernière carte en pause en sort", await activeAbove("Attendre la livraison"))
await board()
check("pause vidée → état vide explicite", await appears(hold.getByText("Rien en pause")))
await page.screenshot({ path: `${OUT}/onhold-empty.png`, fullPage: true })

// On remet la carte en pause pour laisser la fixture dans son état de départ.
await card("Attendre la livraison").dragTo(hold)
check("l'état vide accepte lui aussi un lâcher", await paused("Attendre la livraison"))

await browser.close()

const failed = results.filter(([ , ok ]) => !ok)
console.log(`\n${results.length - failed.length}/${results.length} critères verts — captures dans ${OUT}`)
process.exit(failed.length === 0 ? 0 : 1)
