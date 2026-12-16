// Screenshot the general calendar + My Events after a real form login.
import { chromium } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const OUT = process.env.OUT || "/tmp/tn-cal"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
mkdirSync(OUT, { recursive: true })

const browser = await chromium.launch()

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([
    page.waitForNavigation({ waitUntil: "networkidle" }),
    page.click('input[type=submit]'),
  ])
}

const desktop = await browser.newContext({ viewport: { width: 1280, height: 1000 }, deviceScaleFactor: 2 })
const page = await desktop.newPage()
const errors = []
page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()) })
await login(page)

const shots = [
  ["calendar", "/calendar?ancienne=1"],
  ["calendar-events-tasks", "/calendar?show=events_tasks&scope=everyone&ancienne=1"],
  ["calendar-new", "/calendar/new?ancienne=1"],
  ["my-events", "/my/events"],
]
for (const [name, path] of shots) {
  await page.goto(`${BASE}${path}`, { waitUntil: "networkidle" })
  await page.waitForTimeout(500)
  await page.screenshot({ path: `${OUT}/${name}.png`, fullPage: true })
}
await desktop.close()

const mobile = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2 })
const mp = await mobile.newPage()
await login(mp)
await mp.goto(`${BASE}/calendar?ancienne=1`, { waitUntil: "networkidle" })
await mp.waitForTimeout(400)
await mp.screenshot({ path: `${OUT}/calendar-mobile.png`, fullPage: true })
await mobile.close()

await browser.close()
console.log("CAL_SHOTS_OK", OUT, "console_errors=", errors.length, errors.slice(0, 5).join(" | "))
