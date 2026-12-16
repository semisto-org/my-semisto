// ISC-13 — verify a Web Push is RECEIVED and handled in a real browser.
// Uses Playwright + Chrome DevTools Protocol ServiceWorker.deliverPushMessage to
// inject a push into the registered service worker (no phone / push service needed).
// The SW handles it (showNotification + postMessage to tabs); we assert the tab
// receives that message → the push was genuinely received and processed.
import { chromium } from "playwright"

const BASE = process.env.BASE || "http://localhost:3000"
const fail = (m) => { console.error("FAIL:", m); process.exit(1) }

const browser = await chromium.launch()
const context = await browser.newContext()
await context.grantPermissions(["notifications"], { origin: BASE })
const page = await context.newPage()
await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "domcontentloaded" })

// Register the SW and start collecting messages it posts to the page.
await page.evaluate(async () => {
  const reg = await navigator.serviceWorker.register("/service-worker")
  await navigator.serviceWorker.ready
  window.__pushes = []
  navigator.serviceWorker.addEventListener("message", (e) => window.__pushes.push(e.data))
  // Ensure the active worker controls/sees this page.
  if (reg.active && !navigator.serviceWorker.controller) { /* uncontrolled is fine; we use includeUncontrolled */ }
})

// Find the SW registrationId via CDP.
const client = await context.newCDPSession(page)
let registrationId = null
client.on("ServiceWorker.workerRegistrationUpdated", ({ registrations }) => {
  const reg = (registrations || []).find((r) => r.scopeURL && r.scopeURL.startsWith(BASE))
  if (reg) registrationId = reg.registrationId
})
await client.send("ServiceWorker.enable")
for (let i = 0; i < 30 && !registrationId; i++) await page.waitForTimeout(100)
if (!registrationId) fail("could not resolve service worker registrationId")

// Inject a synthetic push exactly as the push service would deliver it.
await client.send("ServiceWorker.deliverPushMessage", {
  origin: BASE,
  registrationId,
  data: JSON.stringify({ title: "Terranova", body: "Tu as une nouvelle notification", path: "/notifications" })
})

// The SW must have received + processed it and messaged the tab.
await page.waitForFunction(() => window.__pushes && window.__pushes.length > 0, { timeout: 8000 })
  .catch(() => fail("service worker did not process the push (no message received)"))

const pushes = await page.evaluate(() => window.__pushes)
const got = pushes.find((p) => p && p.type === "push")
if (!got) fail(`unexpected SW messages: ${JSON.stringify(pushes)}`)
if (got.title !== "Terranova" || !/nouvelle notification/.test(got.body)) fail(`wrong payload: ${JSON.stringify(got)}`)

console.log("PASS: Web Push received + handled by the service worker (ISC-13) →", JSON.stringify(got))
await browser.close()
process.exit(0)
