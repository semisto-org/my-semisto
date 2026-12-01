// Screenshot key screens. Session cookie via COOKIE env (curl-obtained).
import { chromium } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const OUT = process.env.OUT || "/tmp/tn-shots"
const COOKIE = process.env.COOKIE
const PAGES = (process.env.PAGES || "home:/,project:/projects/1,adminland:/adminland,poles:/adminland/poles,contacts:/adminland/contacts,tasks:/my/tasks").split(",").map(s => s.split(":"))
mkdirSync(OUT, { recursive: true })

const browser = await chromium.launch()
const cookie = COOKIE ? [{ name: "session_id", value: COOKIE, domain: "localhost", path: "/" }] : []

async function shoot(label, width, height) {
  const ctx = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 2 })
  if (cookie.length) await ctx.addCookies(cookie)
  const page = await ctx.newPage()
  for (const [name, path] of PAGES) {
    await page.goto(`${BASE}${path}`, { waitUntil: "networkidle" })
    await page.waitForTimeout(400)
    await page.screenshot({ path: `${OUT}/${name}-${label}.png` })
  }
  await ctx.close()
}

await shoot("desktop", 1280, 900)
await browser.close()
console.log("SHOTS_OK", OUT)
