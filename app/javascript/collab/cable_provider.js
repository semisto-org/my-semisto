import { Y, Awareness, encodeAwarenessUpdate, applyAwarenessUpdate, removeAwarenessStates } from "collab-vendor"
import { createConsumer } from "@rails/actioncable"

// ISC-1437→1440 (2026-09-21) — LE FOURNISSEUR Yjs SUR ACTIONCABLE. C'est le
// pendant client de `CollabDocChannel` : il porte les mises à jour locales au
// serveur, applique celles des autres, relaie les curseurs (awareness), et
// compacte quand le journal s'allonge.
//
// ── Ce qu'il garantit, et comment ────────────────────────────────────────────
//   • RIEN N'EST PERDU HORS LIGNE : une mise à jour émise sans abonnement
//     confirmé attend dans `queue` et part à l'`init` suivant. À la
//     reconnexion, l'état COMPLET est renvoyé une fois (idempotent chez Yjs) :
//     ce que le serveur a manqué pendant la coupure revient par là.
//   • LA COMPACTION NE SUPPRIME QUE DU CONTIGU : `applied` n'avance que si le
//     `seq` reçu est exactement le suivant ; un `seq` en avance attend dans
//     `pending`. L'instantané envoyé au serveur ne dit jamais plus que ce que
//     ce client a réellement appliqué sans trou (voir `CollabDoc#snapshot!`).
//   • LE SEMIS EST DÉLÉGUÉ : le serveur désigne UN client (`seed: true`) et lui
//     passe l'HTML existant ; ce fournisseur ne fait que le transmettre à
//     `onSeed`, l'éditeur sait le parser.
const CHUNK = 0x8000
const b64 = (u8) => {
  let s = ""
  for (let i = 0; i < u8.length; i += CHUNK) s += String.fromCharCode.apply(null, u8.subarray(i, i + CHUNK))
  return btoa(s)
}
const unb64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0))

const SNAPSHOT_EVERY = 30      // mises à jour appliquées entre deux compactions
const AWARENESS_BEAT = 15000   // ms — le protocole awareness périme à 30 s

export class CableProvider {
  constructor(doc, { subjectType, subjectId, consumer = null }) {
    this.doc = doc
    this.awareness = new Awareness(doc)
    this.client = (crypto.randomUUID?.() || Math.random().toString(36).slice(2))
    this.applied = 0
    this.pending = new Set()
    this.snapshotAt = 0
    this.queue = []
    this.ready = false
    this.readonly = false
    this.everSynced = false
    this.onSeed = null
    this.onStatus = null
    this.consumer = consumer || createConsumer()

    this.subscription = this.consumer.subscriptions.create(
      { channel: "CollabDocChannel", subject_type: subjectType, subject_id: subjectId },
      {
        received: (message) => this.#received(message),
        rejected: () => this.#status("rejected"),
        // L'`init` ARRIVE AVANT la confirmation d'abonnement (ActionCable
        // transmet dans `subscribed`, puis confirme) : ne pas repasser en
        // « connexion » par-dessus un état déjà synchronisé.
        connected: () => { if (!this.ready) this.#status("connecting") },
        disconnected: () => { this.ready = false; this.#status("offline") }
      }
    )

    this.onDocUpdate = (update, origin) => {
      if (origin === this) return
      this.#send(update)
    }
    this.doc.on("update", this.onDocUpdate)

    this.onAwarenessUpdate = ({ added, updated, removed }, origin) => {
      if (origin === "remote") return
      const changed = added.concat(updated, removed)
      this.#sendAwareness(encodeAwarenessUpdate(this.awareness, changed))
    }
    this.awareness.on("update", this.onAwarenessUpdate)
    this.beat = setInterval(() => {
      if (this.ready) this.#sendAwareness(encodeAwarenessUpdate(this.awareness, [ this.doc.clientID ]))
    }, AWARENESS_BEAT)
  }

  destroy() {
    clearInterval(this.beat)
    removeAwarenessStates(this.awareness, [ this.doc.clientID ], "local")
    this.doc.off("update", this.onDocUpdate)
    this.awareness.off("update", this.onAwarenessUpdate)
    this.subscription?.unsubscribe()
  }

  #status(state) { this.onStatus?.(state) }

  #received(message) {
    switch (message.type) {
      case "init": {
        this.readonly = Boolean(message.readonly)
        this.doc.transact(() => {
          if (message.state) Y.applyUpdate(this.doc, unb64(message.state), this)
          for (const [ , payload ] of message.updates || []) Y.applyUpdate(this.doc, unb64(payload), this)
        }, this)
        this.applied = Number(message.seq || 0)
        this.snapshotAt = this.applied
        this.pending.clear()
        this.ready = true
        if (message.seed && message.html) this.onSeed?.(message.html)
        // Ce qui a été écrit sans connexion part maintenant, dans l'ordre.
        const queued = this.queue.splice(0)
        for (const update of queued) this.#send(update)
        // Reconnexion : l'état complet, une fois — idempotent, et c'est la
        // seule façon de rattraper ce que le serveur a manqué.
        if (this.everSynced && queued.length === 0) this.#send(Y.encodeStateAsUpdate(this.doc))
        this.everSynced = true
        // Nos curseurs, pour ceux qui étaient déjà là.
        this.#sendAwareness(encodeAwarenessUpdate(this.awareness, [ this.doc.clientID ]))
        this.#status(this.readonly ? "readonly" : "online")
        break
      }
      case "update": {
        if (message.client !== this.client) Y.applyUpdate(this.doc, unb64(message.payload), this)
        this.#track(Number(message.seq))
        break
      }
      case "awareness": {
        if (message.client !== this.client) applyAwarenessUpdate(this.awareness, unb64(message.payload), "remote")
        break
      }
    }
  }

  #track(seq) {
    if (seq === this.applied + 1) {
      this.applied = seq
      while (this.pending.delete(this.applied + 1)) this.applied += 1
    } else if (seq > this.applied) {
      this.pending.add(seq)
    }
    if (!this.readonly && this.applied - this.snapshotAt >= SNAPSHOT_EVERY) this.#scheduleSnapshot()
  }

  #scheduleSnapshot() {
    clearTimeout(this.snapshotTimer)
    this.snapshotTimer = setTimeout(() => this.#snapshot(), 2000)
  }

  #snapshot() {
    if (!this.ready || this.readonly) return
    const seq = this.applied
    this.subscription.perform("snapshot", { state: b64(Y.encodeStateAsUpdate(this.doc)), seq })
    this.snapshotAt = seq
  }

  #send(update) {
    if (this.readonly) return
    if (!this.ready) { this.queue.push(update); return }
    this.subscription.perform("update", { payload: b64(update), client: this.client })
  }

  #sendAwareness(encoded) {
    if (!this.ready) return
    this.subscription.perform("awareness", { payload: b64(encoded), client: this.client })
  }
}
