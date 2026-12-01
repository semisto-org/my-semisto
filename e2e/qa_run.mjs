// Le RUNNER de la QA Playwright (durcissement 4.6) — une commande, un verdict.
//
// Joue la batterie déclarée ci-dessous contre le serveur local (BASE forcé
// pour tous : les scripts historiques portaient des défauts d'époque — 3000
// est l'ANCIENNE app) et sort un tableau PASS/FAIL + un code de sortie global.
//
// Run : cd e2e && bun qa_run.mjs
//       BASE=http://localhost:3200 bun qa_run.mjs   (défaut)
import { spawnSync } from "node:child_process"

const BASE = process.env.BASE || "http://localhost:3200"

// La batterie 4.6, chaque entrée avec sa raison. Étendre ICI (une ligne) quand
// un nouveau flux mérite la QA rejouable.
const BATTERIE = [
  ["qa_core_flows.mjs", "shell / dock / commentaires / Card Table / Calendrier — desktop + mobile, écritures comprises"],
  ["responsive_audit.mjs", "aucun débordement horizontal sur les écrans connectés à 390px"]
]

const resultats = []
for (const [script, raison] of BATTERIE) {
  const debut = Date.now()
  const run = spawnSync("bun", [script], {
    cwd: import.meta.dirname,
    env: { ...process.env, BASE },
    encoding: "utf8",
    timeout: 300_000
  })
  const duree = ((Date.now() - debut) / 1000).toFixed(1)
  const sortie = (run.stdout || "") + (run.stderr || "")
  const ok = run.status === 0
  resultats.push({ script, raison, ok, duree })
  console.log(`\n━━ ${script} (${duree}s) — ${ok ? "PASS" : "FAIL"}`)
  if (!ok) console.log(sortie.split("\n").slice(-25).join("\n"))
}

console.log("\n═══ QA 4.6 — récapitulatif ═══")
for (const { script, raison, ok, duree } of resultats) {
  console.log(`${ok ? "✓" : "✗"} ${script.padEnd(24)} ${duree.padStart(6)}s — ${raison}`)
}
const echecs = resultats.filter((x) => !x.ok)
console.log(echecs.length === 0 ? "\nPASS: batterie QA 4.6 verte" : `\nFAIL: ${echecs.length} script(s) rouges`)
process.exit(echecs.length === 0 ? 0 : 1)
