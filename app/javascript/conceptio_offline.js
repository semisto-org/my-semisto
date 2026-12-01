// #751 — LE MAGASIN LOCAL ET LA FILE DE SYNCHRONISATION DU MODE OFFLINE.
//
// Ce module ne connaît ni le canvas ni Stimulus : il tient la donnée qui doit
// survivre à la fermeture de l'app (IndexedDB), parle au service worker, et
// rejoue les écritures au retour du réseau. Le contrôleur du canvas s'en sert ;
// il ne le duplique pas.
//
// ══ POURQUOI IL N'Y A PAS DE « FILE » AU SENS CLASSIQUE ══════════════════
//
// Une file d'opérations (POST puis PATCH puis PATCH…) rejouée dans l'ordre est
// le patron habituel, et il est ici inutilement fragile : le PATCH d'un calque
// REMPLACE ses traits, il n'y a donc rien à accumuler. On garde donc l'ÉTAT
// désiré de chaque calque et deux drapeaux — « ce calque n'existe pas encore au
// serveur » et « ses traits ne sont pas à jour au serveur ». Rejouer, c'est
// réconcilier cet état. Un rejeu interrompu, doublé ou repris trois heures plus
// tard donne le même résultat, sans logique de reprise.
//
// Le périmètre volontairement étroit de l'issue (calques de dessin NOUVEAUX
// uniquement) rend cette réconciliation sans conflit par construction : rien de
// ce qui existait avant la coupure ne peut être écrasé.

const DB_NAME = "terranova-offline"
const DB_VERSION = 1
const STORE = "sketch_layers"

let dbPromise = null

function openDb() {
  if (dbPromise) return dbPromise
  dbPromise = new Promise((resolve, reject) => {
    if (!("indexedDB" in window)) { reject(new Error("IndexedDB indisponible")); return }
    const request = indexedDB.open(DB_NAME, DB_VERSION)
    request.onupgradeneeded = () => {
      const db = request.result
      if (!db.objectStoreNames.contains(STORE)) {
        const store = db.createObjectStore(STORE, { keyPath: "key" })
        store.createIndex("conceptId", "conceptId", { unique: false })
      }
    }
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
  })
  return dbPromise
}

// Une transaction IndexedDB, rendue en promesse. `run` peut rendre soit une
// valeur directe, soit une `IDBRequest` dont on veut le résultat — c'est la
// seule subtilité, et elle évite un `requestValue` par appel.
function tx(mode, run) {
  return openDb().then((db) => new Promise((resolve, reject) => {
    const transaction = db.transaction(STORE, mode)
    const store = transaction.objectStore(STORE)
    let outcome
    try { outcome = run(store) } catch (error) { reject(error); return }
    let value = outcome
    if (outcome instanceof IDBRequest) {
      value = undefined
      outcome.onsuccess = () => { value = outcome.result }
    }
    transaction.oncomplete = () => resolve(value)
    transaction.onerror = () => reject(transaction.error)
    transaction.onabort = () => reject(transaction.error)
  }))
}

// ── Le magasin ────────────────────────────────────────────────────────────

export const OfflineStore = {
  key: (conceptId, localId) => `${conceptId}:${localId}`,

  async put(record) {
    return tx("readwrite", (store) => { store.put(record); return record })
  },

  async get(conceptId, localId) {
    return tx("readonly", (store) => store.get(OfflineStore.key(conceptId, localId)))
  },

  async allFor(conceptId) {
    const rows = await tx("readonly", (store) => store.index("conceptId").getAll(String(conceptId)))
    return rows || []
  },

  async remove(conceptId, localId) {
    return tx("readwrite", (store) => { store.delete(OfflineStore.key(conceptId, localId)); return true })
  },

  async clearFor(conceptId) {
    const rows = await OfflineStore.allFor(conceptId)
    return tx("readwrite", (store) => {
      rows.forEach((row) => store.delete(row.key))
      return rows.length
    })
  },

  // Ce qui n'est pas encore arrivé au serveur. C'est CE compte qui interdit de
  // quitter le mode offline sans avertissement.
  async pendingFor(conceptId) {
    const rows = await OfflineStore.allFor(conceptId)
    return rows.filter((row) => row.pendingCreate || row.dirty)
  },

  // L'état désiré d'un calque, écrit à chaque debounce du crayon.
  async record({ conceptId, localId, clientUid = null, serverId = null, name = null, strokes = [], pendingCreate = false, dirty = true }) {
    return OfflineStore.put({
      key: OfflineStore.key(conceptId, localId),
      conceptId: String(conceptId),
      localId: String(localId),
      clientUid, serverId, name, strokes, pendingCreate, dirty,
      updatedAt: Date.now()
    })
  }
}

// ── Le service worker ─────────────────────────────────────────────────────

let registration = null

export const OfflineWorker = {
  supported: () => "serviceWorker" in navigator && "caches" in window,

  // ENREGISTRER NE DOIT JAMAIS ÊTRE LE CHEMIN CRITIQUE HORS LIGNE.
  // Mesuré au banc système, réseau coupé par CDP : `register()` part chercher
  // le script du worker, n'obtient rien, et sa promesse NE SE RÈGLE PAS — ni
  // résolue, ni rejetée. Tout `await` posé dessus gèle en silence, et c'est
  // exactement ce qui était arrivé à la sortie du mode offline : aucun message,
  // aucune erreur, un bouton qui ne fait rien. On demande donc d'abord le
  // worker DÉJÀ là (`controller`, puis `getRegistration()` — deux lectures
  // locales), et on ne tente un vrai enregistrement qu'en dernier recours.
  async register() {
    if (!OfflineWorker.supported()) return null
    if (registration) return registration
    try {
      registration = await navigator.serviceWorker.getRegistration()
      if (!registration) registration = await navigator.serviceWorker.register("/service-worker")
      return registration
    } catch (error) {
      return null
    }
  },

  // Au TOUT PREMIER pré-chargement, aucun worker ne contrôle encore la page et
  // celui qui vient d'être enregistré est en `installing` — un message posté à
  // un worker en installation lui parvient, il l'aura à l'activation. Sans ce
  // repli, la première activation partait dans le vide et la jauge ne bougeait
  // jamais.
  async send(message) {
    if (!OfflineWorker.supported()) return false
    const reg = navigator.serviceWorker.controller ? null : await OfflineWorker.register()
    const target = navigator.serviceWorker.controller || reg?.active || reg?.waiting || reg?.installing
    if (!target) return false
    target.postMessage(message)
    return true
  },

  // Le service worker répond aux clients par `postMessage` : on écoute la page,
  // pas un canal dédié — c'est ce qui permet au pré-chargement de DIFFUSER son
  // avancement au lieu de rendre un seul verdict à la fin.
  listen(handler) {
    if (!OfflineWorker.supported()) return () => {}
    const wrapped = (event) => {
      const data = event.data || {}
      if (typeof data.type === "string" && data.type.startsWith("offline:")) handler(data)
    }
    navigator.serviceWorker.addEventListener("message", wrapped)
    return () => navigator.serviceWorker.removeEventListener("message", wrapped)
  }
}

// ── Le rejeu ──────────────────────────────────────────────────────────────

async function freshCsrfToken() {
  try {
    const response = await fetch("/csrf_token", { headers: { Accept: "application/json" }, credentials: "same-origin" })
    if (!response.ok) return null
    const data = await response.json()
    if (data.token) {
      // La page vit peut-être depuis des heures : son <meta> doit suivre, sinon
      // le PROCHAIN enregistrement en ligne repartirait avec le jeton périmé.
      const meta = document.querySelector('meta[name="csrf-token"]')
      if (meta) meta.content = data.token
      return data.token
    }
  } catch (error) { /* toujours hors ligne : le rejeu retentera */ }
  return null
}

function currentToken() {
  return document.querySelector('meta[name="csrf-token"]')?.content || ""
}

// Un POST/PATCH qui retente UNE fois sur 422, jeton rafraîchi. C'est le cas
// exact d'un iPad resté trois heures hors ligne.
async function writeJson(url, method, body) {
  const send = (token) => fetch(url, {
    method,
    headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": token },
    credentials: "same-origin",
    body: JSON.stringify(body)
  })

  let response = await send(currentToken())
  if (response.status === 422 || response.status === 403) {
    const token = await freshCsrfToken()
    if (token) response = await send(token)
  }
  return response
}

// Réconcilie l'état local avec le serveur. Rend un compte-rendu, jamais une
// exception : l'appelant l'affiche, et ce qui a échoué reste en magasin.
export async function replayOffline({ conceptId, createUrl, updateUrlFor }) {
  const pending = await OfflineStore.pendingFor(conceptId)
  if (!pending.length) return { total: 0, synced: 0, failed: [], mapping: {} }

  await freshCsrfToken()

  const mapping = {}
  const failed = []
  let synced = 0

  for (const row of pending) {
    try {
      let serverId = row.serverId

      if (row.pendingCreate && !serverId) {
        const response = await writeJson(createUrl, "POST", {
          concept_id: conceptId, client_uid: row.clientUid, name: row.name
        })
        if (!response.ok) { failed.push(row); continue }
        serverId = String((await response.json()).id)
        mapping[row.localId] = serverId
        await OfflineStore.put({ ...row, serverId, pendingCreate: false })
      }

      if (!serverId) { failed.push(row); continue }

      const response = await writeJson(updateUrlFor(serverId), "PATCH", { sketch_layer: { strokes: row.strokes } })
      if (!response.ok) { failed.push(row); continue }

      await OfflineStore.put({ ...row, serverId, pendingCreate: false, dirty: false })
      synced += 1
    } catch (error) {
      failed.push(row)
    }
  }

  return { total: pending.length, synced, failed, mapping }
}
