// Card Table UI verification (ISC-120→134.1) — desktop + mobile.
// Run: cd e2e && QA_TABLE=/card_tables/46 bun card_table_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const TABLE = process.env.QA_TABLE || "/card_tables/46"
const OUT = process.env.OUT || "/tmp/ct-shots"
mkdirSync(OUT, { recursive: true })

const r = {}
const errors = []

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', "demo@terranova.test")
  await page.fill('input[name="password"]', "password-demo-123")
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}
const has = async (loc) => (await loc.count()) > 0

const browser = await chromium.launch()

// ---------------- DESKTOP ----------------
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop: " + m.text()) })
  await login(page)
  await page.goto(`${BASE}${TABLE}`, { waitUntil: "networkidle" })

  r.board_loaded = await has(page.getByText("Triage", { exact: false }))
  await page.screenshot({ path: `${OUT}/board-desktop.png`, fullPage: true })

  // ISC-123/124 — add-card → new card form
  const add = page.getByRole("link", { name: /Ajouter une carte/ }).first()
  r.add_card_link = await has(add)
  if (r.add_card_link) {
    await add.click(); await page.waitForLoadState("networkidle")
    r.new_card_form = page.url().includes("/cards/new") && await has(page.locator('input[name="card[title]"]'))
    r.new_card_assignees = await has(page.locator('select[name="card[assignee_ids][]"]'))
    r.new_card_trix = await has(page.locator("trix-editor"))
    await page.screenshot({ path: `${OUT}/new-card-desktop.png`, fullPage: true })
  }

  // ISC-125/126/134.1 — card detail
  await page.goto(`${BASE}${TABLE}`, { waitUntil: "networkidle" })
  const card = page.getByRole("link", { name: /Réparer la clôture/ }).first()
  r.card_on_board = await has(card)
  if (r.card_on_board) {
    await card.click(); await page.waitForLoadState("networkidle")
    r.detail_move = await has(page.locator('select[name="card[card_column_id]"]'))
    r.detail_subtasks = await has(page.getByText("Sous-tâches"))
    r.detail_fraction = await has(page.getByText("0/2"))
    r.detail_spine_buttons = await has(page.getByRole("button", { name: /Suivre|Booster|corbeille/i }))
    r.detail_comment_box = await has(page.locator("trix-editor"))
    await page.screenshot({ path: `${OUT}/card-detail-desktop.png`, fullPage: true })
  }

  // ISC-131.2/131.3/129/130 — work column ••• menu
  await page.goto(`${BASE}${TABLE}`, { waitUntil: "networkidle" })
  const menus = page.locator("details summary").filter({ hasText: "•••" })
  r.menu_count = await menus.count()
  if (r.menu_count > 1) {
    await menus.nth(1).click(); await page.waitForTimeout(150)
    r.menu_color = await has(page.getByText("Couleur"))
    r.menu_on_hold = await has(page.getByText(/Activer la pause|Désactiver la pause/))
    r.menu_watch = await has(page.getByText(/Suivre cette colonne|Ne plus suivre/))
    r.menu_archive = await has(page.getByRole("button", { name: "Archiver" }))
    await page.screenshot({ path: `${OUT}/col-menu-desktop.png` })
    await page.keyboard.press("Escape")
  }

  // ISC-129 — On Hold zone
  r.on_hold_zone = await has(page.getByText("En pause"))
  r.held_card = await has(page.getByText(/Commande pépinière/))

  // ISC-131.4 — collapse (round-trip, per user)
  const collapse = page.getByTitle("Réduire").first()
  r.collapse_btn = await has(collapse)
  if (r.collapse_btn) {
    await collapse.click(); await page.waitForLoadState("networkidle")
    r.collapse_held_hidden = !(await has(page.getByText(/Commande pépinière/)))
    await page.screenshot({ path: `${OUT}/collapsed-desktop.png`, fullPage: true })
    const expand = page.getByTitle("Déployer").first()
    if (await has(expand)) await expand.click().then(() => page.waitForLoadState("networkidle"))
  }

  // ISC-134 — filter
  await page.goto(`${BASE}${TABLE}`, { waitUntil: "networkidle" })
  const q = page.getByPlaceholder("Filtrer…")
  r.filter_field = await has(q)
  if (r.filter_field) {
    await q.fill("pommiers"); await q.press("Enter"); await page.waitForLoadState("networkidle"); await page.waitForTimeout(300)
    r.filter_keeps_match = await has(page.getByText(/Planter les pommiers/))
    r.filter_hides_rest = !(await has(page.getByText(/Réparer la clôture/)))
    await page.screenshot({ path: `${OUT}/filtered-desktop.png` })
  }

  // ISC-123 — Shift+M
  await page.goto(`${BASE}${TABLE}`, { waitUntil: "networkidle" })
  await page.click("h1"); await page.keyboard.press("Shift+M"); await page.waitForTimeout(700)
  r.shiftM_newcard = page.url().includes("/cards/new")

  // ISC-128 — drag (best-effort; HTML5 DnD is finicky in automation)
  await page.goto(`${BASE}${TABLE}`, { waitUntil: "networkidle" })
  try {
    await page.getByText(/Planter les pommiers/).first().dragTo(page.locator('[data-card-drag-target="column"]').nth(1))
    await page.waitForTimeout(500)
    r.drag_no_crash = true
  } catch (e) { r.drag_no_crash = false; r.drag_err = String(e).slice(0, 100) }

  r.desktop_console_errors = errors.filter((e) => e.startsWith("desktop")).length
  await ctx.close()
}

// ---------------- MOBILE ----------------
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile: " + m.text()) })
  await login(page)
  await page.goto(`${BASE}${TABLE}`, { waitUntil: "networkidle" })
  r.mobile_board = await has(page.getByText("Triage", { exact: false }))
  await page.screenshot({ path: `${OUT}/board-mobile.png`, fullPage: true })
  const cl = page.getByRole("link", { name: /Réparer la clôture/ }).first()
  if (await has(cl)) {
    await cl.click(); await page.waitForLoadState("networkidle")
    r.mobile_detail_move = await has(page.locator('select[name="card[card_column_id]"]'))
    await page.screenshot({ path: `${OUT}/card-detail-mobile.png`, fullPage: true })
  }
  r.mobile_console_errors = errors.filter((e) => e.startsWith("mobile")).length
  await ctx.close()
}

await browser.close()
console.log("CT_CHECK " + JSON.stringify(r, null, 2))
if (errors.length) console.log("CONSOLE_ERRORS " + JSON.stringify(errors.slice(0, 10), null, 2))
