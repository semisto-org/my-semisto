# e2e — Playwright UI/PWA checks

The project verifies UI/PWA with **Playwright** (see root `CLAUDE.md`).

## Setup
```bash
cd e2e && bun install        # uses the already-cached Playwright chromium
```

## Push receipt (ISC-13)
With the app running on `http://localhost:3000`:
```bash
cd e2e && bun push_receipt.mjs
```
Registers the service worker, injects a Web Push via Chrome DevTools Protocol
(`ServiceWorker.deliverPushMessage`) exactly as the push service would, and asserts
the SW receives + handles it (notification shown + tab notified). Prints `PASS:` on success.

Override the target with `BASE=https://app.semisto.org bun push_receipt.mjs`.

## QA 4.6 — la batterie scénarisée (rejouable)
```bash
cd e2e && bun qa_run.mjs          # BASE=http://localhost:3200 par défaut
```
Le runner joue la batterie déclarée dans `qa_run.mjs` (chaque entrée avec sa
raison) et sort un tableau PASS/FAIL + un code de sortie global :
- `qa_core_flows.mjs` — shell / dock / commentaires / Card Table / Calendrier,
  desktop + mobile, écritures comprises (projet dédié « QA vol de nuit »,
  idempotent — créé par l'UI au premier run, réutilisé ensuite) ;
- `responsive_audit.mjs` — aucun débordement horizontal à 390px sur les
  écrans connectés.

Les autres `*_check.mjs` restent des vérifications ponctuelles d'époque (ids
de données en dur) — utiles en debug, pas dans la batterie.

## Banc système Rails (Capybara) — `bin/system-tests`
Le banc complet (`test/system/`, 246 tests) se lance par **`bin/system-tests`**
— 3 workers par défaut : le parallélisme standard (~10 Chrome headless) perd
des clics/submits synthétiques sous charge (#696, mesuré par seed). Chrome
SYSTÈME par défaut (l'épinglage 149 gelait sur macOS à jour, #518) ;
`PINNED_CHROME=1` ré-épingle en secours. Ordre reproductible :
`bin/system-tests -- --seed N`.
