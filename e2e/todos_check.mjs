// To-dos (1077) — assigner + échéance à la création : desktop + mobile.
// Pré-requis : app sur BASE + login + un todoset avec ≥1 liste (SET=<id>).
// Run: cd e2e && BASE=http://localhost:3010 SET=60 bun todos_check.mjs
import { chromium, devices } from "playwright"
import { mkdirSync } from "node:fs"

const BASE = process.env.BASE || "http://localhost:3000"
const SET = process.env.SET || "60"
const EMAIL = process.env.EMAIL || "demo@terranova.test"
const PASSWORD = process.env.PASSWORD || "password-demo-123"
const OUT = process.env.OUT || "/tmp/todos-shots"
mkdirSync(OUT, { recursive: true })

const errors = []
const has = async (loc) => (await loc.count()) > 0

async function login(page) {
  await page.goto(`${BASE}/session/new?with=password`, { waitUntil: "networkidle" })
  await page.fill('input[name="email_address"]', EMAIL)
  await page.fill('input[name="password"]', PASSWORD)
  await Promise.all([page.waitForNavigation({ waitUntil: "networkidle" }), page.click("input[type=submit]")])
}

async function checkTodos(page, label) {
  const r = {}
  await page.goto(`${BASE}/todosets/${SET}`, { waitUntil: "networkidle" })

  const form = page.locator("[data-testid=todo-add-form]").first()
  r.add_form = await has(form)
  // Parité 1077 : le form d'ajout expose le picker d'assignés + l'échéance.
  r.assignee_picker = await has(form.locator("[data-testid=todo-add-assignees]"))
  r.due_field = await has(form.locator("[data-testid=todo-add-due]"))
  if (!(r.add_form && r.assignee_picker && r.due_field)) { errors.push(`${label}: form d'ajout incomplet`); return r }

  // Crée une tâche avec titre + assigné + échéance.
  const title = `Tâche ${label} ${Math.floor(Date.now() / 1000) % 100000}`
  await form.locator('input[name="todo[title]"]').fill(title)
  // sélectionne le premier assigné disponible
  const sel = form.locator("[data-testid=todo-add-assignees]")
  const optVal = await sel.locator("option").first().getAttribute("value")
  if (optVal) await sel.selectOption(optVal)
  await form.locator("[data-testid=todo-add-due]").fill("2026-09-01")
  // Attend la fin du POST de création AVANT de naviguer (sinon le fetch Turbo est annulé).
  await Promise.all([
    page.waitForResponse((res) => res.request().method() === "POST" && res.url().includes("/todos")).catch(() => null),
    form.locator('input[type=submit]').click(),
  ])
  await page.waitForLoadState("networkidle").catch(() => {})

  // Recharge la page (déterministe, sans flakiness Turbo) : la tâche apparaît.
  await page.goto(`${BASE}/todosets/${SET}`, { waitUntil: "networkidle" })
  r.todo_created = await has(page.getByText(title))
  await page.screenshot({ path: `${OUT}/todos-${label}.png`, fullPage: true })
  return r
}

const browser = await chromium.launch()
const results = {}
{
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("desktop console: " + m.text()) })
  await login(page)
  results.desktop = await checkTodos(page, "desktop")
  await ctx.close()
}
{
  const ctx = await browser.newContext({ ...devices["iPhone 13"] })
  const page = await ctx.newPage()
  page.on("console", (m) => { if (m.type() === "error") errors.push("mobile console: " + m.text()) })
  await login(page)
  results.mobile = await checkTodos(page, "mobile")
  await ctx.close()
}
await browser.close()
console.log(JSON.stringify(results, null, 2))
const keys = ["add_form", "assignee_picker", "due_field", "todo_created"]
const ok = ["desktop", "mobile"].every((d) => keys.every((k) => results[d]?.[k])) && errors.length === 0
if (errors.length) console.log("ERREURS:\n" + errors.join("\n"))
console.log(ok ? "PASS: To-dos assigner+échéance à la création OK desktop + mobile" : "FAIL: voir résultats")
process.exit(ok ? 0 : 1)
