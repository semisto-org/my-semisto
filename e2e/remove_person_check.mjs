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

async function run(label, contextOpts) {
  const browser = await chromium.launch()
  const context = await browser.newContext(contextOpts)
  const page = await context.newPage()
  // Auto-accept the turbo confirm dialog.
  page.on("dialog", d => d.accept())
  const errors = []
  try {
    await login(page)
    await page.goto(`${BASE}/adminland/people`)
    await page.waitForLoadState("networkidle")

    // There must be at least one "Retirer" button on the people screen.
    const removeButtons = page.locator('[data-testid=remove-person]')
    const before = await removeButtons.count()
    if (before === 0) { errors.push("no remove-person button on the people screen"); return errors }

    // Scope precisely to a throwaway row ("Jetable Loop …") — never an admin row.
    const throwRows = page.locator("div.justify-between").filter({ hasText: /Jetable Loop/ })
    const jetableBefore = await throwRows.count()
    if (jetableBefore === 0) { errors.push("no throwaway 'Jetable Loop' row to remove"); return errors }
    const rowRemove = throwRows.first().getByRole("button", { name: "Retirer" })
    await rowRemove.click()
    // Wait for the Turbo redirect to re-render (the clicked node detaches).
    await rowRemove.waitFor({ state: "detached", timeout: 6000 }).catch(() => {})
    await page.waitForLoadState("networkidle")

    // Deterministic: one fewer throwaway row after the removal.
    const jetableAfter = await page.locator("div.justify-between").filter({ hasText: /Jetable Loop/ }).count()
    if (jetableAfter !== jetableBefore - 1) errors.push(`throwaway rows ${jetableBefore} → ${jetableAfter} (expected -1)`)
  } catch (e) {
    errors.push(`${label} threw: ${e.message}`)
  } finally {
    await browser.close()
  }
  return errors
}

// Desktop performs the actual removal; mobile just asserts the button renders
// (only one throwaway row was seeded).
const desktop = await run("desktop", { viewport: { width: 1280, height: 900 } })

const browser = await chromium.launch()
const ctx = await browser.newContext({ ...devices["iPhone 13"] })
const page = await ctx.newPage()
const mobileErrors = []
try {
  await login(page)
  await page.goto(`${BASE}/adminland/people`)
  await page.waitForLoadState("networkidle")
  if (await page.locator('[data-testid=remove-person]').count() === 0) mobileErrors.push("no remove-person button (mobile)")
} catch (e) { mobileErrors.push(`mobile threw: ${e.message}`) } finally { await browser.close() }

const all = [...desktop.map(e => `[desktop] ${e}`), ...mobileErrors.map(e => `[mobile] ${e}`)]
if (all.length) { console.log("FAIL\n" + all.join("\n")); process.exit(1) }
console.log("PASS — 1093 remove person from hub, desktop(remove)+mobile(button)")
