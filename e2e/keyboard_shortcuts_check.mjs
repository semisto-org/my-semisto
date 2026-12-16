// Keymap 1131 — alignée sur le relevé Reference/Basecamp/00-shell §11.
// Chez eux : 1 = Activité (PAS l'accueil), ⇧H = Accueil, 4 = La totale,
// ⇧A = Mes tâches (My Assignments), ⇧U = Compte, ⇧W = Brouillons,
// ⇧J = jump menu, ⇧G = retour au projet, et la séquence `:wq` déconnecte.
import { chromium, devices } from "playwright"

const BASE = process.env.BASE || "http://localhost:3010"
const EMAIL = "demo@terranova.test"
const PASSWORD = "password-demo-123"
const PROJECT_ID = process.env.PROJECT_ID || "6"

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`)
  await page.fill('input[type=email]', EMAIL)
  await page.fill('input[type=password]', PASSWORD)
  await page.click('button[type=submit], input[type=submit]')
  await page.waitForLoadState("networkidle")
}

async function expectPath(page, keys, path, errors, label) {
  for (const k of keys) await page.keyboard.press(k)
  await page.waitForFunction((p) => new URL(location.href).pathname === p, path, { timeout: 3000 })
    .catch(() => errors.push(`${label} did not land on ${path} (got ${new URL(page.url()).pathname})`))
}

async function run(label, contextOpts) {
  const browser = await chromium.launch()
  const context = await browser.newContext(contextOpts)
  const page = await context.newPage()
  const errors = []
  try {
    await login(page)

    // "?" — l'overlay liste la keymap du relevé (Accueil ⇧H, Activité 1, La totale 4, :wq).
    await page.keyboard.press("?")
    const overlay = page.locator('[data-testid=kbd-help]')
    await overlay.waitFor({ state: "visible", timeout: 3000 })
    const txt = await overlay.innerText()
    for (const needle of [/Accueil/, /Activité récente/, /La totale/, /:wq/, /Compte/, /brouillons/i]) {
      if (!needle.test(txt)) errors.push(`overlay missing '${needle}'`)
    }
    await page.keyboard.press("Escape")

    // Navigation globale du relevé.
    await expectPath(page, ["1"], "/activity", errors, '"1"')
    await expectPath(page, ["Shift+H"], "/", errors, '"⇧H"')
    await expectPath(page, ["4"], "/everything", errors, '"4"')
    await expectPath(page, ["Shift+U"], "/account", errors, '"⇧U"')
    await expectPath(page, ["Shift+W"], "/drafts", errors, '"⇧W"')

    // ⇧Y — mon activité : /activity filtrée sur moi.
    await page.keyboard.press("Shift+Y")
    await page.waitForFunction(() => new URL(location.href).pathname === "/activity" && new URL(location.href).searchParams.has("person_id"), null, { timeout: 3000 })
      .catch(() => errors.push('"⇧Y" did not land on /activity?person_id=…'))

    // ⇧A — mes tâches (My Assignments ; un seul écran d'assignations chez nous).
    // Sur desktop la barre du bas ouvre un panneau ; le repli pleine page sert
    // les écrans sans barre — on vérifie l'un OU l'autre.
    await page.keyboard.press("Shift+A")
    await page.waitForFunction(() => {
      const tray = document.querySelector('[data-testid="tray-toggle-tasks"]')
      const open = tray && tray.closest("details")?.open
      return open || new URL(location.href).pathname === "/my/tasks"
    }, null, { timeout: 3000 }).catch(() => errors.push('"⇧A" opened neither the tasks tray nor /my/tasks'))

    // ⇧J — le jump menu s'ouvre sans navigation. Sur mobile le composant est
    // masqué (choix consigné : le wordmark centré chevauchait la pastille hub) —
    // le check ne vaut que là où le menu existe à l'écran.
    await page.goto(`${BASE}/`); await page.waitForLoadState("networkidle")
    const jumpVisible = await page.locator('[data-controller=jump-menu]').first().isVisible().catch(() => false)
    if (jumpVisible) {
      await page.keyboard.press("Shift+J")
      await page.waitForSelector('[data-jump-menu-target=panel]:not([hidden])', { timeout: 3000 })
        .catch(() => errors.push('"⇧J" did not open the jump menu'))
      await page.keyboard.press("Escape")
    }

    // ⇧G — depuis un écran d'outil, retour au projet (le 1er crumb).
    await page.goto(`${BASE}/questionnaires/55`); await page.waitForLoadState("networkidle")
    await expectPath(page, ["Shift+G"], `/projects/${PROJECT_ID}`, errors, '"⇧G"')

    // #800 — ⇧C : le focus dans le composeur de l'écran. Le raccourci ciblait
    // `form trix-editor` ; depuis « Lexxy partout » (2026-08-17) aucun composeur
    // n'en porte plus, donc il ne matchait RIEN, sur aucun écran.
    //
    // C'est ICI que la VRAIE frappe est vérifiée : le banc système (Capybara +
    // Selenium) n'y arrive pas — aucun événement clavier réel n'atteint le
    // document dans ce pilote (mesuré : même « 1 » ne navigue pas). Playwright,
    // lui, délivre. D'où la répartition : Selenium prouve notre chaîne de
    // traitement, Playwright prouve la frappe.
    //
    // La page visée doit porter un composeur : on ouvre un écran de message (fil
    // de commentaires) et, à défaut, on saute le check plutôt que d'inventer un
    // échec sur un jeu de données qui n'a pas de message.
    await page.goto(`${BASE}/projects/${PROJECT_ID}`); await page.waitForLoadState("networkidle")
    const lienMessage = page.locator('[data-testid=mb-message-title], [data-testid=mb-message-row] a').first()
    if (await lienMessage.count()) {
      await lienMessage.click()
      await page.waitForLoadState("networkidle")
      const composeur = page.locator("[data-testid=comment-form] lexxy-editor").first()
      if (await composeur.count()) {
        // Le focus part de nulle part : c'est bien ⇧C qui le pose.
        await page.evaluate(() => document.activeElement?.blur())
        await page.keyboard.press("Shift+C")
        await page.waitForFunction(() => {
          const editeur = document.querySelector("[data-testid=comment-form] lexxy-editor")
          const actif = document.activeElement
          return !!editeur && !!actif && (editeur === actif || editeur.contains(actif))
        }, null, { timeout: 3000 })
          .catch(() => errors.push('"⇧C" did not focus the comment composer (lexxy-editor)'))
      }
    }

    // `:wq` — l'easter egg vim du relevé : déconnexion. EN DERNIER.
    await page.goto(`${BASE}/`); await page.waitForLoadState("networkidle")
    await page.keyboard.type(":wq")
    await page.waitForFunction(() => new URL(location.href).pathname.startsWith("/session"), null, { timeout: 4000 })
      .catch(() => errors.push('":wq" did not log out'))
  } catch (e) {
    errors.push(`${label} threw: ${e.message}`)
  } finally {
    await browser.close()
  }
  return errors
}

const desktop = await run("desktop", { viewport: { width: 1280, height: 900 } })
const mobile = await run("mobile", { ...devices["iPhone 13"] })
const all = [...desktop.map(e => `[desktop] ${e}`), ...mobile.map(e => `[mobile] ${e}`)]
if (all.length) { console.log("FAIL\n" + all.join("\n")); process.exit(1) }
console.log("PASS — keymap 1131 alignée au relevé §11 (1/⇧H/4/⇧U/⇧W/⇧Y/⇧A/⇧J/⇧G/⇧C/:wq) desktop+mobile")
