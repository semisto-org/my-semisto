import { chromium, devices } from "playwright"

const BASE = process.env.BASE || "http://localhost:3010"
const QUESTION = process.env.QUESTION || "90"
const EMAIL = "demo@terranova.test"
const PASSWORD = "password-demo-123"

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`)
  await page.fill('input[type=email]', EMAIL)
  await page.fill('input[type=password]', PASSWORD)
  await page.click('button[type=submit], input[type=submit]')
  await page.waitForLoadState("networkidle")
}

async function run(label, contextOpts) {
  const browser = await chromium.launch()
  const context = await browser.newContext(contextOpts)
  const page = await context.newPage()
  const errors = []
  try {
    await login(page)
    await page.goto(`${BASE}/questions/${QUESTION}`)
    await page.waitForLoadState("networkidle")

    // The feed shows the "Répondre" composer (a real automatic check-in prompt).
    const answerBtn = page.getByRole("button", { name: "Répondre" })
    if (await answerBtn.count() === 0) { errors.push("no 'Répondre' composer on the check-in feed"); return errors }

    const answer = `Réponse E2E ${label} ${Date.now()}`
    const editor = page.locator("trix-editor").first()
    await editor.click()
    await editor.type(answer)
    await answerBtn.first().click()

    // Deterministic: the posted answer text shows up in the feed after the Turbo update.
    await page.getByText(answer, { exact: false }).waitFor({ state: "visible", timeout: 6000 })
      .catch(() => errors.push("posted answer not visible in the feed"))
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
console.log("PASS — 1067 automatic check-in answered in-browser, desktop+mobile")
