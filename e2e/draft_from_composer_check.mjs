import { chromium, devices } from "playwright"

const BASE = process.env.BASE || "http://localhost:3010"
const BOARD = process.env.BOARD || "1"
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
    await page.goto(`${BASE}/message_boards/${BOARD}/messages/new`)
    await page.waitForLoadState("networkidle")

    const saveBtn = page.locator('[data-testid=save-draft]')
    if (await saveBtn.count() === 0) { errors.push("no save-draft button on composer"); return errors }

    const title = `Brouillon ${label} ${Date.now()}`
    await page.fill('input[name="message[title]"]', title)
    // Trix editor — type into the contenteditable.
    const editor = page.locator('trix-editor')
    await editor.click()
    await editor.type("Corps du brouillon")

    // Clicking "Enregistrer le brouillon" redirects to /drafts (formaction).
    await Promise.all([
      page.waitForURL(u => new URL(u).pathname === "/drafts", { timeout: 5000 }),
      saveBtn.click(),
    ]).catch(() => errors.push("save-draft did not land on /drafts"))

    // The freshly saved draft appears in the list.
    const body = await page.locator("body").innerText()
    if (!body.includes(title)) errors.push(`draft "${title}" not visible in /drafts list`)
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
console.log("PASS — 1130 save-as-draft from message composer, desktop+mobile")
