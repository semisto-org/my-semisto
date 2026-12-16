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

async function setLocale(page, code) {
  await page.goto(`${BASE}/account/language`)
  await page.waitForLoadState("networkidle")
  await page.selectOption('[data-testid=account-locale]', code)
  await Promise.all([
    page.locator('[data-testid=account-locale]').waitFor({ state: "detached", timeout: 6000 }).catch(() => {}),
    page.locator('[data-testid=account-language-submit]').click(),
  ])
  await page.waitForLoadState("networkidle")
}

async function run(label, contextOpts) {
  const browser = await chromium.launch()
  const context = await browser.newContext(contextOpts)
  const page = await context.newPage()
  const errors = []
  try {
    await login(page)
    // Switch to English and confirm a known account string renders in English.
    await setLocale(page, "en")
    const enText = await page.locator("body").innerText()
    if (!/Account & settings/i.test(enText)) errors.push("account page not in English after switching to en")
    if (!/Interface language/i.test(enText)) errors.push("'Interface language' label missing under en")
  } catch (e) {
    errors.push(`${label} threw: ${e.message}`)
  } finally {
    // Always restore French so the shared demo account is left in FR.
    try { await setLocale(page, "fr") } catch {}
    await browser.close()
  }
  return errors
}

const desktop = await run("desktop", { viewport: { width: 1280, height: 900 } })
const mobile = await run("mobile", { ...devices["iPhone 13"] })
const all = [...desktop.map(e => `[desktop] ${e}`), ...mobile.map(e => `[mobile] ${e}`)]
if (all.length) { console.log("FAIL\n" + all.join("\n")); process.exit(1) }
console.log("PASS — 1166 language switch (fr→en→fr) via account selector, desktop+mobile")
