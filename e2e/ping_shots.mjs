import { chromium } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const OUT = process.env.OUT || "/tmp/tn-ping"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const GROUP = process.env.GROUP || "3"
mkdirSync(OUT, { recursive: true })

const browser = await chromium.launch()
const ctx = await browser.newContext({ viewport: { width: 1180, height: 920 }, deviceScaleFactor: 2 })
const page = await ctx.newPage()
const errors = []
page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()) })

await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
await page.fill('input[name="email_address"]', EMAIL)
await page.fill('input[name="password"]', PASSWORD)
await Promise.all([ page.waitForNavigation({ waitUntil: "networkidle" }), page.click('input[type=submit]') ])

for (const [name, path] of [ ["pings-index", "/pings"], ["pings-group", `/pings/${GROUP}`], ["hey-sidebar", "/notifications"] ]) {
  await page.goto(`${BASE}${path}`, { waitUntil: "networkidle" })
  await page.waitForTimeout(400)
  await page.screenshot({ path: `${OUT}/${name}.png`, fullPage: true })
}
await browser.close()
console.log("PING_SHOTS_OK", OUT, "console_errors=", errors.length, errors.slice(0, 5).join(" | "))
