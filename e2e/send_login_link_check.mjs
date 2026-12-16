import { chromium, devices } from "playwright"

const BASE = process.env.BASE || "http://localhost:3010"
const EMAIL = "demo@terranova.test"
const PASSWORD = "password-demo-123"

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`)
  await page.fill('input[type=email]', EMAIL)
  await page.fill('input[type=password]', PASSWORD)
  await page.click('button[type=submit], input[type=submit]')
  await page.waitForLoadState("networkidle")
}

async function run(label, contextOpts, doSend) {
  const browser = await chromium.launch()
  const context = await browser.newContext(contextOpts)
  const page = await context.newPage()
  const errors = []
  try {
    await login(page)
    await page.goto(`${BASE}/adminland/people`)
    await page.waitForLoadState("networkidle")

    if (await page.locator('[data-testid=send-login-link]').count() === 0) {
      errors.push(`no send-login-link button (${label})`); return errors
    }
    if (!doSend) return errors // mobile: just assert the button renders

    // Scope to the throwaway row and send its login link.
    const row = page.locator("div.justify-between").filter({ hasText: /Jetable Link/ }).first()
    if (await row.count() === 0) { errors.push("no throwaway 'Jetable Link' row"); return errors }
    await row.getByRole("button", { name: "Envoyer un lien de connexion" }).click()

    // Deterministic: the confirmation banner appears after the Turbo redirect.
    await page.getByText(/Lien de connexion envoyé/i).waitFor({ state: "visible", timeout: 6000 })
      .catch(() => errors.push("login-link confirmation banner not shown"))
  } catch (e) {
    errors.push(`${label} threw: ${e.message}`)
  } finally {
    await browser.close()
  }
  return errors
}

const desktop = await run("desktop", { viewport: { width: 1280, height: 900 } }, true)
const mobile = await run("mobile", { ...devices["iPhone 13"] }, false)
const all = [...desktop.map(e => `[desktop] ${e}`), ...mobile.map(e => `[mobile] ${e}`)]
if (all.length) { console.log("FAIL\n" + all.join("\n")); process.exit(1) }
console.log("PASS — 1185 send login link, desktop(send)+mobile(button)")
