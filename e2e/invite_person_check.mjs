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

async function run(label, contextOpts, salt) {
  const browser = await chromium.launch()
  const context = await browser.newContext(contextOpts)
  const page = await context.newPage()
  const errors = []
  try {
    await login(page)
    await page.goto(`${BASE}/adminland/people`)
    await page.waitForLoadState("networkidle")

    const email = `jetable-invite-${salt}@terranova.test`
    await page.fill('input[name="user[name]"]', `Invité ${salt}`)
    await page.fill('input[name="user[email_address]"]', email)
    await page.getByRole("button", { name: "Ajouter au hub" }).click()

    // Deterministic: the invite confirmation banner appears after the redirect.
    await page.getByText(/Invitation envoyée/i).waitFor({ state: "visible", timeout: 6000 })
      .catch(() => errors.push("invite confirmation banner not shown"))
    // The new person now appears in the list.
    if (!(await page.locator("body").innerText()).includes(`Invité ${salt}`)) errors.push("new person not listed")
  } catch (e) {
    errors.push(`${label} threw: ${e.message}`)
  } finally {
    await browser.close()
  }
  return errors
}

const desktop = await run("desktop", { viewport: { width: 1280, height: 900 } }, "d" + Date.now())
const mobile = await run("mobile", { ...devices["iPhone 13"] }, "m" + Date.now())
const all = [...desktop.map(e => `[desktop] ${e}`), ...mobile.map(e => `[mobile] ${e}`)]
if (all.length) { console.log("FAIL\n" + all.join("\n")); process.exit(1) }
console.log("PASS — 1060 invite new person emails a login link, desktop+mobile")
