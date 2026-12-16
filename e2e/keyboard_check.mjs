import { chromium } from "playwright"

const BASE = process.env.BASE || "http://localhost:3000"
const browser = await chromium.launch()
const page = await (await browser.newContext()).newPage()
const errors = []
page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()) })

await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
await page.fill('input[name="email_address"]', "demo@terranova.test")
await page.fill('input[name="password"]', "password-demo-123")
await Promise.all([ page.waitForNavigation({ waitUntil: "networkidle" }), page.click('input[type=submit]') ])

const result = {}
await page.goto(`${BASE}/`, { waitUntil: "networkidle" })
await page.click("body")
await page.keyboard.press("2")
await page.waitForURL("**/calendar", { timeout: 5000 }).catch(() => {})
result.key2_calendar = page.url().includes("/calendar")

await page.keyboard.press("Shift+E")
await page.waitForURL("**/my/events", { timeout: 5000 }).catch(() => {})
result.shiftE_myevents = page.url().includes("/my/events")

await page.keyboard.press("Shift+S")
await page.waitForURL("**/notifications", { timeout: 5000 }).catch(() => {})
result.shiftS_sidebar = page.url().includes("/notifications")

await page.keyboard.press("?")
await page.waitForTimeout(250)
result.help_overlay = await page.isVisible("[data-testid=kbd-help]")

result.console_errors = errors.length
console.log("KBD_CHECK " + JSON.stringify(result))
await browser.close()
