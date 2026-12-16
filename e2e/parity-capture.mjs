// Gate 2 — capture du côté TERRANOVA pour le diff de parité (↔ captures d'or Basecamp).
//
// Pour chaque article de Reference/Basecamp/parity-routes.json, ouvre l'écran Terranova
// équivalent (desktop + mobile), et enregistre les captures dans
//   Reference/Basecamp/terranova-shots/<article>/<viewport>-<routeLabel>.png
// puis écrit terranova-shots/manifest.json (miroir du manifest des captures d'or).
//
// Le diff lui-même est fait par Reference/Basecamp/tools/parity-diff.ts (un VLM compare
// structure/agencement, PAS les couleurs/typo/langue — la charte reste « Humus & Prune »).
//
// Usage (app dev lancée sur localhost:3000) :
//   cd e2e && bun parity-capture.mjs                 # set pilote (_pilot du route-map)
//   cd e2e && bun parity-capture.mjs 1075 1063       # articles précis
//   BASE=https://app.semisto.org EMAIL=… PASSWORD=… bun parity-capture.mjs
import { chromium, devices } from "playwright"
import { mkdirSync, writeFileSync, readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"

const HERE = dirname(fileURLToPath(import.meta.url))
const BC_DIR = join(HERE, "..", "Reference", "Basecamp")
const ROUTES = JSON.parse(readFileSync(join(BC_DIR, "parity-routes.json"), "utf8"))
const OUT_ROOT = join(BC_DIR, "terranova-shots")

const BASE = process.env.BASE || ROUTES._base_default || "http://localhost:3000"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"

const argArticles = process.argv.slice(2).map((s) => s.replace(/\D/g, "")).filter(Boolean)
const articles = (argArticles.length ? argArticles : (ROUTES._pilot || Object.keys(ROUTES.articles)).map(String))
  .filter((a) => ROUTES.articles[a])

const VIEWPORTS = [
  { name: "desktop", opts: { viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 } },
  { name: "mobile", opts: { ...devices["iPhone 13"] } },
]

// Login best-effort : si le formulaire e-mail/mot de passe est présent on l'utilise,
// sinon (dev déjà authentifié / accès ouvert) on continue sans échouer.
async function login(ctx) {
  const page = await ctx.newPage()
  try {
    await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle", timeout: 15000 })
    const email = page.locator('input[name="email_address"]')
    if ((await email.count()) > 0) {
      await email.fill(EMAIL)
      await page.fill('input[name="password"]', PASSWORD)
      await Promise.all([
        page.waitForNavigation({ waitUntil: "networkidle" }).catch(() => {}),
        page.click("input[type=submit], button[type=submit]"),
      ])
    }
  } catch {
    // pas de formulaire de login accessible → on suppose l'accès déjà ouvert
  }
  await page.close()
}

// Moteur d'interaction déclaratif : joue une séquence d'actions avant le screenshot,
// pour exposer une affordance masquée (menu, popover, résultats de recherche).
// Steps supportés (best-effort, chacun avale son erreur) :
//   { click: "sel" } · { hover: "sel" } · { fill: ["sel","texte"] } · { type: ["sel","txt"] }
//   { press: "Touche" } · { waitFor: "sel" } · { wait: ms } · { scrollTo: "sel" }
// Un « sel » peut être un sélecteur CSS ou du texte Playwright (`text=…`, `role=…`).
// Retourne true si TOUS les steps ont réussi (capture fiable), false sinon.
async function runInteraction(page, steps) {
  let allOk = true
  for (const step of steps) {
    try {
      if (step.click) await page.click(step.click, { timeout: 5000 })
      else if (step.hover) await page.hover(step.hover, { timeout: 5000 })
      else if (step.fill) await page.fill(step.fill[0], step.fill[1], { timeout: 5000 })
      else if (step.type) { await page.click(step.type[0], { timeout: 5000 }); await page.keyboard.type(step.type[1]) }
      else if (step.press) await page.keyboard.press(step.press)
      else if (step.waitFor) await page.waitForSelector(step.waitFor, { timeout: 5000 })
      else if (step.scrollTo) await page.locator(step.scrollTo).first().scrollIntoViewIfNeeded({ timeout: 5000 })
      else if (typeof step.wait === "number") await page.waitForTimeout(step.wait)
    } catch {
      allOk = false // sélecteur absent / step échoué → capture non fiable, on le signale
    }
  }
  await page.waitForTimeout(300)
  return allOk
}

const browser = await chromium.launch()
const manifest = {}
const summary = []

for (const vp of VIEWPORTS) {
  const ctx = await browser.newContext(vp.opts)
  await login(ctx)
  const page = await ctx.newPage()

  for (const article of articles) {
    const entry = ROUTES.articles[article]
    manifest[article] ||= { article: Number(article), label: entry.label, shots: [] }
    // gate1_only articles (ou toute entrée sans routes) n'ont pas d'écran hôte à
    // capturer — on les note et on continue (ne pas casser tout le viewport).
    if (!Array.isArray(entry.routes) || entry.routes.length === 0) {
      manifest[article].gate1_only = entry.gate1_only === true
      manifest[article].reason = entry.reason || "aucune route mappée"
      summary.push(`${article} ${vp.name} (skip: ${manifest[article].reason})`)
      continue
    }
    let idx = 0
    for (const route of entry.routes) {
      idx += 1
      const nn = String(idx).padStart(2, "0")
      const rel = join("terranova-shots", article, `${vp.name}-${nn}.png`)
      const abs = join(BC_DIR, rel)
      mkdirSync(dirname(abs), { recursive: true })
      let status = "ok"
      let interacted = null
      try {
        const resp = await page.goto(`${BASE}${route.path}`, { waitUntil: "networkidle", timeout: 15000 })
        const code = resp ? resp.status() : 0
        // Écran de login = non authentifié / accès refusé → capture inutile.
        if (page.url().includes("/session/new")) status = "auth_failed"
        else if (code >= 400) status = `http_${code}`
        await page.waitForTimeout(500)
        // Capture pilotée par interaction : certains articles (menus, popovers, états
        // de recherche) n'exposent l'affordance qu'après une action → on la joue AVANT
        // le shoot. Chaque step est best-effort ; on note si tout a réussi.
        if (Array.isArray(route.interact) && route.interact.length) {
          interacted = await runInteraction(page, route.interact)
        }
        // `clip` : capture UNIQUEMENT l'élément visé (menu/panneau) pour matcher un golden
        // en cadrage serré, au lieu du plein écran. Fallback viewport si l'élément manque.
        if (route.clip) {
          await page.locator(route.clip).first().screenshot({ path: abs, timeout: 5000 })
            .catch(async () => { await page.screenshot({ path: abs, fullPage: false }) })
        } else {
          await page.screenshot({ path: abs, fullPage: !route.interact })
        }
      } catch (e) {
        status = `error:${String(e).slice(0, 80)}`
      }
      const shot = { viewport: vp.name, route: route.path, label: route.label, local: rel, status }
      if (interacted !== null) shot.interacted = interacted
      manifest[article].shots.push(shot)
      summary.push(`${article} ${vp.name} ${route.path} → ${status}`)
    }
  }
  await ctx.close()
}

await browser.close()
mkdirSync(OUT_ROOT, { recursive: true })
writeFileSync(join(OUT_ROOT, "manifest.json"), JSON.stringify(manifest, null, 2))
console.log(summary.join("\n"))
console.log(`\nCAPTURE_OK ${articles.length} article(s) → ${OUT_ROOT}/manifest.json`)
