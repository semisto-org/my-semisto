// Terranova service worker — Web Push, et le mode offline de Conceptio (#751).
//
// ══ CE QUE CE FICHIER GARANTIT ═══════════════════════════════════════════
//
// 1. TANT QU'AUCUN CACHE OFFLINE N'EXISTE, CE SERVICE WORKER NE TOUCHE À RIEN.
//    Le handler `fetch` sort AVANT tout traitement (`return` sans
//    `respondWith`) : le navigateur fait exactement ce qu'il faisait avant.
//    C'est la garantie de non-régression du comportement online — elle est
//    structurelle, pas déclarative.
//
// 2. LE CACHE EST PAR UTILISATEUR. Un poste partagé (le iPad du bureau) ne doit
//    pas servir à Maëlle le plan qu'Anne a pré-chargé : le nom du cache porte
//    l'identifiant de l'utilisateur, et la page annonce le sien à chaque
//    montage (`offline:session`) — tout cache d'un AUTRE utilisateur est
//    supprimé sur-le-champ. L'isolation inter-hubs, elle, tient par
//    construction : chaque URL mise en cache est une URL de recording
//    (identifiant global, gardé par `visible_recording!` au moment du
//    pré-chargement), et deux hubs ne partagent jamais un identifiant.
//
// 3. RIEN N'EST MIS EN CACHE À L'INSU DE L'UTILISATEUR. Le handler `fetch` ne
//    remplit JAMAIS le cache ; seul le pré-chargement explicite, déclenché par
//    le bouton « Mode offline », écrit dedans.

const OFFLINE_PREFIX = "tn-offline-v1"

// Cache-first pour ce qui est immuable PAR SON URL (empreinte, identifiant de
// blob, indices de tuile) : servir la copie locale ne peut pas rendre une
// version périmée, et c'est ce qui rend l'ouverture instantanée sur iPad.
// Tout le reste est network-first, cache en secours.
const IMMUTABLE = [
  /^\/assets\//,
  /^\/concepts\/\d+\/tiles\//,
  /^\/concepts\/\d+\/geo_layers\//,
  /^\/rails\/active_storage\//
]

const cacheName = (userId, scope) => `${OFFLINE_PREFIX}:u${userId}:${scope}`
const isOurs = (name) => name.startsWith(`${OFFLINE_PREFIX}:`)
const ownerOf = (name) => name.split(":")[1]

self.addEventListener("install", () => self.skipWaiting())
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()))

// ── Web Push ───────────────────────────────────────────────────────────

self.addEventListener("push", (event) => {
  if (!event.data) return
  const payload = event.data.json()
  const title = payload.title || "My Semisto"
  const options = {
    body: payload.body || "",
    icon: "/my-semisto-192.png",
    badge: "/my-semisto-192.png",
    data: { path: payload.path || "/" }
  }
  event.waitUntil((async () => {
    try { await self.registration.showNotification(title, options) } catch (e) { /* display may be unavailable; still notify tabs */ }
    // Let open tabs react live (e.g. refresh the Hey! badge).
    const tabs = await self.clients.matchAll({ includeUncontrolled: true, type: "window" })
    tabs.forEach((tab) => tab.postMessage({ type: "push", title, body: options.body, path: options.data.path }))
    // L'app est fermée ou en arrière-plan : un point sur l'icône du Dock dit
    // qu'il y a du nouveau. Le chiffre exact revient dès qu'une page s'ouvre
    // (contrôleur `app-badge`, qui lit le compteur du serveur).
    if (!tabs.some((tab) => tab.visibilityState === "visible") && self.navigator.setAppBadge) {
      try { await self.navigator.setAppBadge() } catch (e) { /* badge indisponible */ }
    }
  })())
})

self.addEventListener("notificationclick", (event) => {
  event.notification.close()
  const path = event.notification.data.path || "/"
  event.waitUntil((async () => {
    const clientList = await clients.matchAll({ type: "window" })
    for (const client of clientList) {
      if (new URL(client.url).pathname === path && "focus" in client) return client.focus()
    }
    // Une fenêtre Terranova est déjà ouverte (l'app du Dock, typiquement) :
    // on la ramène devant et on l'emmène au message, plutôt que d'ouvrir une
    // fenêtre de plus à chaque clic.
    const existing = clientList.find((client) => "focus" in client && "navigate" in client)
    if (existing) {
      try {
        const focused = await existing.focus()
        return await (focused || existing).navigate(path)
      } catch (e) {
        // `navigate` refuse une page que ce worker ne contrôle pas encore.
      }
    }
    if (clients.openWindow) return clients.openWindow(path)
  })())
})

// ── Le mode offline (#751) ────────────────────────────────────────────────

// Vrai dès qu'un cache offline existe. Recalculé à chaque écriture ET au
// démarrage du worker : un service worker peut être réveillé à froid par une
// navigation, sans qu'aucun message ne l'ait précédé.
let hasOfflineCaches = null

async function refreshOfflineFlag() {
  const names = await caches.keys()
  hasOfflineCaches = names.some(isOurs)
  return hasOfflineCaches
}

async function offlineMatch(request) {
  const names = (await caches.keys()).filter(isOurs)
  for (const name of names) {
    const cache = await caches.open(name)
    const hit = await cache.match(request, { ignoreSearch: false })
    if (hit) return hit
  }
  return null
}

self.addEventListener("fetch", (event) => {
  const request = event.request
  if (request.method !== "GET") return
  const url = new URL(request.url)
  if (url.origin !== self.location.origin) return
  // Le canal temps réel n'a rien à faire ici, et un `Range:` (audio/vidéo) se
  // sert mal depuis un cache complet.
  if (url.pathname.startsWith("/cable") || request.headers.has("range")) return
  // Le drapeau est connu et négatif : on ne s'interpose pas du tout.
  if (hasOfflineCaches === false) return

  event.respondWith((async () => {
    if (hasOfflineCaches === null) await refreshOfflineFlag()
    if (!hasOfflineCaches) return fetch(request)

    if (IMMUTABLE.some((re) => re.test(url.pathname))) {
      const hit = await offlineMatch(request)
      if (hit) return hit
      return fetch(request)
    }

    try {
      // Network-first : online, la réponse est CELLE DU SERVEUR, à l'octet près.
      return await fetch(request)
    } catch (error) {
      const hit = await offlineMatch(request)
      if (hit) return hit
      throw error
    }
  })())
})

// LA RÉPONSE PART EN DIFFUSION, PAS À `event.source`.
// Au premier pré-chargement, la page qui parle n'est PAS ENCORE CONTRÔLÉE par
// le worker (elle a été servie avant qu'il ne s'installe). Mesuré au banc
// système : le message arrive bien au worker, mais sa réponse à `event.source`
// n'atteint jamais la page — la jauge reste figée à 0 et le mode ne dit jamais
// qu'il est prêt. `clients.matchAll` avec `includeUncontrolled` les touche
// toutes, exactement comme le fait déjà le handler `push` au-dessus.
async function broadcast(message) {
  const tabs = await self.clients.matchAll({ includeUncontrolled: true, type: "window" })
  tabs.forEach((tab) => tab.postMessage(message))
}

self.addEventListener("message", (event) => {
  const data = event.data || {}
  if (typeof data.type !== "string" || !data.type.startsWith("offline:")) return
  const reply = (message) => broadcast(message)

  switch (data.type) {
    case "offline:session":
      event.waitUntil(dropForeignCaches(data.userId).then(reply))
      break
    case "offline:preload":
      event.waitUntil(preload(data, reply))
      break
    case "offline:purge":
      event.waitUntil(purge(data.userId, data.scope).then(reply))
      break
    case "offline:status":
      event.waitUntil(status(data.userId, data.scope).then(reply))
      break
  }
})

// Un poste partagé : les caches d'un autre utilisateur partent, sans discuter.
async function dropForeignCaches(userId) {
  const names = await caches.keys()
  const foreign = names.filter((n) => isOurs(n) && ownerOf(n) !== `u${userId}`)
  await Promise.all(foreign.map((n) => caches.delete(n)))
  await refreshOfflineFlag()
  return { type: "offline:session-ok", dropped: foreign.length }
}

// Le pré-chargement. Concurrence bornée (4) : un iPad sur une 4G médiocre
// n'aime pas cinquante requêtes simultanées, et le Géoportail encore moins
// (`WalOnMapClient` documente sa fragilité en rafale).
const PRELOAD_CONCURRENCY = 4

async function preload({ userId, scope, urls }, reply) {
  const list = [...new Set((urls || []).filter(Boolean))]
  const cache = await caches.open(cacheName(userId, scope))
  hasOfflineCaches = true

  let done = 0
  const failed = []
  const queue = list.slice()

  const worker = async () => {
    while (queue.length) {
      const url = queue.shift()
      try {
        // `cache: "reload"` : on veut l'octet frais du serveur, pas ce que le
        // cache HTTP du navigateur traîne peut-être depuis hier.
        const response = await fetch(url, { credentials: "same-origin", cache: "reload" })
        if (!response.ok) throw new Error(`HTTP ${response.status}`)
        await cache.put(url, response.clone())
      } catch (error) {
        // Un échec partiel NE BLOQUE PAS l'activation : les tuiles WalOnMap
        // indisponibles sont exactement le cas prévu par l'issue. On le
        // nomme, on continue.
        failed.push(url)
      }
      done += 1
      reply({ type: "offline:progress", scope, done, total: list.length, failed: failed.length })
    }
  }

  await Promise.all(Array.from({ length: Math.min(PRELOAD_CONCURRENCY, list.length || 1) }, worker))
  await refreshOfflineFlag()
  reply({ type: "offline:ready", scope, done, total: list.length, failed })
}

async function purge(userId, scope) {
  await caches.delete(cacheName(userId, scope))
  await refreshOfflineFlag()
  return { type: "offline:purged", scope }
}

async function status(userId, scope) {
  const names = await caches.keys()
  const name = cacheName(userId, scope)
  if (!names.includes(name)) return { type: "offline:status-ok", scope, cached: 0 }
  const cache = await caches.open(name)
  const keys = await cache.keys()
  return { type: "offline:status-ok", scope, cached: keys.length }
}
