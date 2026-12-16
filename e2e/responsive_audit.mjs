// Audit responsive mobile (SEQUENCING 1.9) — l'oracle est le DÉBORDEMENT :
// sur iPhone 13 (390 px), aucune page ne doit défiler horizontalement
// (`scrollWidth > clientWidth` sur l'élément racine). Un tableau large DOIT
// défiler dans SON conteneur (`overflow-x-auto`), jamais faire défiler la
// page. La probe balaie les écrans globaux, les 8 outils du projet démo et
// les pages d'item, et collecte aussi les erreurs console.
//
// Rejouable : bun e2e/responsive_audit.mjs (BASE=http://localhost:3200).
import { chromium, devices } from "playwright"

const BASE = process.env.BASE || "http://localhost:3010"
const EMAIL = "demo@terranova.test"
const PASSWORD = "password-demo-123"

// Les ids sont ceux des données démo (projet 6 « Chantier démo UI »).
const SCREENS = [
  "/", "/activity", "/calendar", "/calendar?view=calendar", "/everything",
  "/reports", "/reports/lineup", "/reports/upcoming", "/reports/overdue",
  "/reports/unassigned", "/reports/assignments", "/reports/activity",
  "/reports/throughput", "/reports/timesheets", "/reports/finance",
  "/pings", "/notifications", "/boosts", "/drafts", "/search?q=verger",
  "/my/tasks", "/my/events", "/my/bookmarks", "/account",
  "/projects/6", "/message_boards/51", "/todosets/52", "/vaults/53",
  "/questionnaires/55", "/questions/86", "/campfires/56", "/card_tables/57",
  "/inboxes/93", "/inbox_forwards/244", "/schedules/54",
  "/projects/6/archived", "/projects/6/trash",
  // Écrans design (autre projet démo que le 6 — trouvés hors du premier balayage).
  "/plans/248"
]

const browser = await chromium.launch()
const context = await browser.newContext({ ...devices["iPhone 13"] })
const page = await context.newPage()
const consoleErrors = []
page.on("console", (m) => { if (m.type() === "error") consoleErrors.push(`${page.url()} — ${m.text()}`) })

await page.goto(`${BASE}/session/new?with=password`)
await page.fill('input[type=email]', EMAIL)
await page.fill('input[type=password]', PASSWORD)
await page.click('button[type=submit], input[type=submit]')
await page.waitForLoadState("networkidle")

const overflows = []
for (const path of SCREENS) {
  const resp = await page.goto(`${BASE}${path}`, { waitUntil: "networkidle" }).catch(() => null)
  if (!resp || resp.status() >= 400) { overflows.push(`${path} — HTTP ${resp ? resp.status() : "ERR"}`); continue }
  const delta = await page.evaluate(() => {
    const el = document.documentElement
    return el.scrollWidth - el.clientWidth
  })
  if (delta > 1) {
    // Nommer les COUPABLES : les éléments plus larges que la racine.
    const culprits = await page.evaluate(() => {
      const max = document.documentElement.clientWidth
      const bad = []
      for (const el of document.querySelectorAll("body *")) {
        const r = el.getBoundingClientRect()
        if (r.width > max + 1 || r.right > max + 1) {
          const id = el.dataset?.testid ? `[${el.dataset.testid}]` : ""
          bad.push(`${el.tagName.toLowerCase()}${id}.${String(el.className).split(" ").slice(0, 3).join(".")} (${Math.round(r.width)}px)`)
          if (bad.length >= 3) break
        }
      }
      return bad
    })
    overflows.push(`${path} — déborde de ${delta}px : ${culprits.join(" · ")}`)
  }
}

await browser.close()

if (overflows.length) {
  console.log(`FAIL — ${overflows.length}/${SCREENS.length} écrans débordent à 390px\n` + overflows.join("\n"))
  if (consoleErrors.length) console.log("\nConsole:\n" + [...new Set(consoleErrors)].slice(0, 10).join("\n"))
  process.exit(1)
}
console.log(`PASS — ${SCREENS.length} écrans sans débordement horizontal à 390px (iPhone 13)`)
if (consoleErrors.length) console.log("Console (non bloquant):\n" + [...new Set(consoleErrors)].slice(0, 10).join("\n"))
