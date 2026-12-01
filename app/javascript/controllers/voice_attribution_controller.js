import { Controller } from "@hotwired/stimulus"

// #1109 (ISC-1017/1018/1019) — L'ÉCRAN « Attribuer les voix ».
//
// Trois gestes, et rien d'autre :
//
//   ÉCOUTER (ISC-1017) — un seul <audio> pour la page. Un bouton de réplique ne
//   charge pas un extrait : il pose `currentTime` et laisse le navigateur
//   chercher. La borne de fin arrête la lecture au bout du passage, sans quoi
//   écouter « une réplique » voudrait dire écouter la suite de la réunion.
//   Le repère posé est aussi écrit en clair sur l'élément (`data-cible`) : un
//   banc headless ne peut pas prouver qu'un son sort, il peut prouver que la
//   tête de lecture vise le bon endroit.
//
//   RENOMMER (ISC-1018) — attribuer une voix repeint IMMÉDIATEMENT toutes ses
//   répliques dans le transcript affiché. C'est ce qui permet de vérifier son
//   choix : si le nom posé produit des phrases incohérentes trois répliques
//   plus loin, on le voit tout de suite.
//
//   ENREGISTRER AU FIL (ISC-1019) — chaque sélecteur part seul, en PATCH JSON.
//   Il n'y a pas de bouton final : fermer l'onglet au milieu d'une séance de
//   vingt minutes ne coûte rien. Les libellés (compteur, pluriel) viennent
//   RÉDIGÉS du serveur — le pluriel est une affaire d'i18n, pas de JavaScript.
export default class extends Controller {
  static targets = ["audio", "counter", "name", "state"]
  static values = { url: String }

  disconnect() {
    this.clearWatch()
  }

  // ── ÉCOUTER ────────────────────────────────────────────────────────────────

  ecouter(event) {
    const audio = this.hasAudioTarget ? this.audioTarget : null
    if (!audio) return

    const start = Number(event.params.start)
    const end = event.params.end === undefined ? null : Number(event.params.end)
    if (Number.isNaN(start)) return

    this.clearWatch()
    audio.dataset.cible = String(start)
    audio.dataset.cibleFin = end === null ? "" : String(end)
    this.seek(audio, start)
    const promise = audio.play()
    if (promise && promise.catch) promise.catch(() => {})
    if (end !== null) this.watchUntil(audio, end)
  }

  // Le repositionnement demande que le navigateur sache où couper. Tant que la
  // durée n'est pas connue, on note l'intention et on la rejoue à l'arrivée des
  // métadonnées — sinon un clic sur la première réplique, juste après le
  // chargement de la page, tomberait dans le vide.
  seek(audio, start) {
    if (audio.readyState >= 1) {
      audio.currentTime = start
      return
    }
    audio.addEventListener("loadedmetadata", () => { audio.currentTime = start }, { once: true })
  }

  watchUntil(audio, end) {
    this.watch = () => {
      if (audio.currentTime >= end) {
        audio.pause()
        this.clearWatch()
      }
    }
    audio.addEventListener("timeupdate", this.watch)
    this.watched = audio
  }

  clearWatch() {
    if (this.watched && this.watch) this.watched.removeEventListener("timeupdate", this.watch)
    this.watch = null
    this.watched = null
  }

  // ── ATTRIBUER ──────────────────────────────────────────────────────────────

  attribuer(event) {
    const select = event.target
    const label = select.dataset.voiceLabel
    const body = new FormData()
    body.append(`voices[${event.params.id}]`, select.value)

    this.paint(label, this.savingText)
    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body
    }).then((r) => r.ok ? r.json() : Promise.reject(r))
      .then((data) => this.apply(data))
      .catch(() => this.paint(label, "⚠︎"))
  }

  apply(data) {
    (data.voices || []).forEach((voix) => {
      this.nameTargets
        .filter((el) => el.dataset.voiceLabel === voix.label)
        .forEach((el) => { el.textContent = voix.name })
      this.paint(voix.label, this.savedText)
    })
    if (this.hasCounterTarget && data.counter) this.counterTarget.textContent = data.counter
  }

  paint(label, text) {
    this.stateTargets
      .filter((el) => el.dataset.voiceLabel === label)
      .forEach((el) => { el.textContent = text })
  }

  get savedText() {
    return this.element.dataset.savedText || ""
  }

  get savingText() {
    return this.element.dataset.savingText || "…"
  }
}
