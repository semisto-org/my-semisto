// QA scénarisée 4.6 — shell / dock / commentaires / Card Table / Calendrier,
// desktop + mobile. AUTOSUFFISANTE et IDEMPOTENTE : réutilise (ou crée par
// l'UI) le projet « QA vol de nuit » et y joue les flux. Les écritures d'un
// run (une carte, un commentaire, horodatés) restent CONTENUES dans ce projet
// dédié — c'est le journal de bord de la QA, pas une pollution de la démo.
//
// Run : cd e2e && bun qa_core_flows.mjs        (BASE par défaut : 3200)
import { chromium, devices } from "playwright"

const BASE = process.env.BASE || "http://localhost:3200"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const PROJECT_NAME = "QA vol de nuit"

const r = {}
const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

// Le projet QA : réutilisé s'il existe (idempotence), créé par l'UI sinon —
// avec les quatre outils des flux cochés au picker de création. Navigation par
// goto(href) : les cartes projets de la home portent le drag de
// réordonnancement (#50), un click synthétique peut y rester sans effet.
async function ensureProject(page) {
  await page.goto(`${BASE}/projects`, { waitUntil: "networkidle" })
  const existing = page.getByRole("link", { name: PROJECT_NAME }).first()
  if (await has(existing)) {
    await page.goto(`${BASE}` + new URL(await existing.evaluate((e) => e.href)).pathname, { waitUntil: "networkidle" })
    return
  }
  await page.goto(`${BASE}/projects/new`, { waitUntil: "networkidle" })
  r.shell_new_project_picker = await has(page.locator("[data-testid=project-tools-picker]"))
  await page.fill('input[name="project[name]"]', PROJECT_NAME)
  for (const tool of ["message_board", "todoset", "card_table", "schedule"]) {
    const box = page.locator(`[data-testid=project-tool-${tool}]`)
    if (await has(box) && !(await box.isChecked().catch(() => false))) await box.check()
  }
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }),
                     page.click("input[type=submit], button[type=submit]")])
}

// L'URL d'un outil depuis le dock — par motif d'URL, pas par libellé (les noms
// d'outils sont renommables par hub), et borné aux TUILES : le premier
// `a[href*=…]` du DOM entier peut être un lien du header ou un lien profond
// (« /messages/123 ») — c'est exactement l'erreur du premier run.
async function toolHref(page, pattern) {
  const tile = page.locator(`a[href*="${pattern}"]:has([data-testid=tool-preview-body])`).first()
  if (await has(tile)) return await tile.getAttribute("href")
  const fallback = page.locator(`main a[href*="${pattern}"]`).first()
  return (await has(fallback)) ? await fallback.getAttribute("href") : null
}

const browser = await chromium.launch()

// ---------------- DESKTOP : les cinq zones, avec écritures ----------------
{
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } })
  const page = await ctx.newPage()
  // « Failed to fetch » : artefact bénin — les GET d'images en cours sont
  // abortés par la navigation suivante (net::ERR_ABORTED) et Turbo les
  // remonte en console.error. Les vrais échecs d'écriture sont attrapés par
  // les oracles MÉTIER (comment_posted, ct_card_created), pas par la console.
  page.on("console", (m) => { if (m.type() === "error" && !m.text().includes("Failed to fetch")) errors.push("desktop: " + m.text()) })
  await login(page)

  // SHELL — le chrome porteur : Accueil, My Bar (trays), recherche, déconnexion.
  await page.goto(`${BASE}/`, { waitUntil: "networkidle" })
  r.shell_home_link = await has(page.getByRole("link", { name: "Accueil" }).first())
  r.shell_my_bar = await has(page.locator("[data-testid=tray-tasks]"))
  r.shell_logout = await has(page.locator("[data-testid=logout]"))
  await page.goto(`${BASE}/search`, { waitUntil: "networkidle" })
  r.shell_search_screen = await has(page.locator('input[name="q"]'))

  // DOCK — le projet QA et ses tuiles d'outils.
  await ensureProject(page)
  r.dock_url_is_project = /\/projects\/\d+/.test(page.url())
  const projectUrl = page.url()
  r.dock_tiles = (await page.locator("[data-testid=tool-preview-body]").count()) >= 3
  const mbHref = await toolHref(page, "/message_boards/")
  const ctHref = await toolHref(page, "/card_tables/")
  const schedHref = await toolHref(page, "/schedules/")
  r.dock_links_tools = Boolean(mbHref && ctHref && schedHref)

  // COMMENTAIRES — un message porte le fil hérité de la spine.
  // Le lien d'un MESSAGE est /messages/<id> : un a[href*="/messages/"] nu
  // attraperait « Nouveau message » (/messages/new) en premier.
  if (mbHref) {
    await page.goto(`${BASE}${mbHref}`, { waitUntil: "networkidle" })
    let msg = page.locator('a[href*="/messages/"]:not([href$="/new"])').first()
    if (!(await has(msg))) {
      // Premier run : publier le message socle par l'UI. Soumission Turbo :
      // waitForNavigation ne voit pas une visite Turbo Drive — on attend l'URL.
      await page.goto(`${BASE}${mbHref.replace(/\?.*$/, "")}/messages/new`, { waitUntil: "networkidle" })
      await page.fill('input[name="message[title]"]', "Message QA — fil de commentaires")
      await page.locator("trix-editor").first().fill("Corps du message QA.")
      await page.locator('input[type=submit][value="Publier"], input[name=commit][value="Publier"]').first().click()
      await page.waitForURL(/\/messages\/\d+/, { timeout: 20000 })
      await page.goto(`${BASE}${mbHref}`, { waitUntil: "networkidle" })
      msg = page.locator('a[href*="/messages/"]:not([href$="/new"])').first()
    }
    await page.goto(`${BASE}` + new URL(await msg.evaluate((e) => e.href)).pathname, { waitUntil: "networkidle" })
    r.comment_thread = await has(page.locator("[data-testid=comment-thread]"))
    r.comment_form = await has(page.locator("[data-testid=comment-form]"))
    if (r.comment_form) {
      const before = await page.locator("[data-testid=comment]").count()
      const stamp = `Commentaire QA ${Date.now()}`
      await page.locator("[data-testid=comment-form] trix-editor").first().fill(stamp)
      await page.locator("[data-testid=comment-form] input[type=submit]").click()
      // Attendre le commentaire RENDU dans le fil — un text= nu matcherait le
      // contenu encore dans l'éditeur, avant même que le POST aboutisse.
      await page.waitForSelector(`[data-testid=comment]:has-text("${stamp}")`, { timeout: 20000 })
      const after = await page.locator("[data-testid=comment]").count()
      r.comment_posted = after === before + 1
    }
  }

  // CARD TABLE — colonnes par défaut + une carte qui naît et atterrit en Triage.
  if (ctHref) {
    await page.goto(`${BASE}${ctHref}`, { waitUntil: "networkidle" })
    // Le dessin réel (art. 1063) : Triage + colonnes de travail en cartes ;
    // les rails Not Now / Terminé sont des liens sans testid, conditionnels
    // aux cartes — le kanban rendu se prouve par ses colonnes.
    r.ct_columns = (await page.locator("[data-testid=card-column]").count()) >= 2
    // « Ajouter une carte » révèle le COMPOSER INLINE de Triage (une des trois
    // entrées d'ajout, art. 1063) : pas de page /cards/new ici — on remplit,
    // Entrée soumet, Turbo Stream pose la carte dans la colonne sans naviguer.
    const add = page.getByRole("link", { name: /Ajouter une carte/ }).first()
    if (await has(add)) {
      await add.click()
      const champ = page.locator('input[name="card[title]"]').first()
      await champ.waitFor({ timeout: 10000 })
      const stamp = `Carte QA ${Date.now()}`
      await champ.fill(stamp)
      await champ.press("Enter")
      await page.waitForSelector(`[data-testid=card-column] a:has-text("${stamp}")`, { timeout: 20000 })
      // La persistance, pas l'optimisme Turbo : la carte est LÀ après rechargement.
      await page.goto(`${BASE}${ctHref}`, { waitUntil: "networkidle" })
      r.ct_card_created = (await page.locator(`a:has-text("${stamp}")`).count()) > 0
    }
  }

  // CALENDRIER — l'outil du projet répond, la grille générale navigue.
  if (schedHref) {
    const resp = await page.goto(`${BASE}${schedHref}`, { waitUntil: "networkidle" })
    r.cal_schedule_screen = resp.ok() && page.url().includes("/schedules/")
  }
  // L'AGENDA est la vue par défaut (DEFAULT_CALENDAR_VIEW, règle produit) ;
  // la grille mensuelle vit derrière ?view=calendar.
  await page.goto(`${BASE}/calendar?ancienne=1`, { waitUntil: "networkidle" })
  r.cal_agenda_default = await has(page.locator("[data-testid=calendar-agenda]"))
  await page.goto(`${BASE}/calendar?view=calendar&ancienne=1`, { waitUntil: "networkidle" })
  r.cal_grid = await has(page.locator("[data-testid=calendar-grid]"))
  const titre = await page.locator("[data-testid=calendar-title]").innerText().catch(() => "")
  const nav = page.locator('a[href*="month="]').first()
  if (await has(nav)) {
    await nav.click()
    await page.waitForURL(/month=/, { timeout: 15000 }) // visite Turbo : attendre l'URL, pas la « navigation »
    const titre2 = await page.locator("[data-testid=calendar-title]").innerText().catch(() => "")
    r.cal_month_nav = titre2 !== "" && titre2 !== titre
  }

  await ctx.close()
}

// ---------------- MOBILE 390 : les mêmes écrans se rendent ----------------
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile: " + m.text()) })
  await login(page)

  await page.goto(`${BASE}/projects`, { waitUntil: "networkidle" })
  const proj = page.getByRole("link", { name: PROJECT_NAME }).first()
  r.m_project_listed = await has(proj)
  if (r.m_project_listed) {
    await page.goto(`${BASE}` + new URL(await proj.evaluate((e) => e.href)).pathname, { waitUntil: "networkidle" })
    r.m_dock_tiles = (await page.locator("[data-testid=tool-preview-body]").count()) >= 3
    const ctHref = await toolHref(page, "/card_tables/")
    if (ctHref) {
      await page.goto(`${BASE}${ctHref}`, { waitUntil: "networkidle" })
      r.m_ct_columns = (await page.locator("[data-testid=card-column]").count()) >= 2
    }
  }
  await page.goto(`${BASE}/calendar?view=calendar&ancienne=1`, { waitUntil: "networkidle" })
  r.m_cal_grid = await has(page.locator("[data-testid=calendar-grid]"))

  await ctx.close()
}

await browser.close()

console.log(JSON.stringify(r, null, 2))
const attendues = [
  "shell_home_link", "shell_my_bar", "shell_logout", "shell_search_screen",
  "dock_url_is_project", "dock_tiles", "dock_links_tools",
  "comment_thread", "comment_form", "comment_posted",
  "ct_columns", "ct_card_created",
  "cal_agenda_default", "cal_grid", "cal_month_nav",
  "m_project_listed", "m_dock_tiles", "m_ct_columns", "m_cal_grid"
]
const manquantes = attendues.filter((k) => !r[k])
if (errors.length) console.log("ERREURS CONSOLE:\n" + errors.join("\n"))
const ok = manquantes.length === 0 && errors.length === 0
console.log(ok ? "PASS: QA 4.6 — shell/dock/commentaires/Card Table/Calendrier, desktop + mobile"
              : "FAIL: " + manquantes.join(", "))
process.exit(ok ? 0 : 1)
