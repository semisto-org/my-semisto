import { Controller } from "@hotwired/stimulus"

// ISC-1437→1442 (2026-09-21) — LA NOTE CO-ÉDITÉE D'UN POINT, côté page. Il
// remplace `agenda_note_controller` (verrou souple + volet lecture) : il n'y a
// plus de plume à prendre, tout le monde écrit dans le MÊME document Yjs, et
// c'est le CRDT qui fusionne — le curseur de personne ne saute, personne n'est
// écrasé.
//
// Trois responsabilités, pas plus :
//   1. MONTER l'éditeur (import dynamique de `collab/editor`, patron
//      `rich-editor` : ~40 modules hors du bootstrap, un échec d'import ne
//      coûte que cet éditeur) ;
//   2. PERSISTER L'HTML — l'extrait sous le point, le mur, l'API et la lecture
//      après coup lisent `AgendaNote#body` : à chaque frappe locale, débattue
//      à 1,5 s, on PATCHe l'HTML sérialisé. Une sauvegarde de FOND (départ de
//      la page) le dit au serveur (`background=1`), qui refuse de vider — la
//      règle du 2026-09-09 ne bouge pas ;
//   3. DIRE L'ÉTAT — connecté, hors ligne, lecture seule, enregistré.
let moduleEditeur = null

export default class extends Controller {
  static targets = [ "editor", "status", "error", "button" ]
  static values = {
    subjectType: String, subjectId: Number, url: String,
    me: Number, name: String, savedLabel: String,
    offlineLabel: String, readonlyLabel: String, connectingLabel: String
  }

  connect() {
    this.lastSent = null
    this.timer = null
    this.detruit = false
    this.flushOnLeave = () => this.#flush({ background: true })
    window.addEventListener("beforeunload", this.flushOnLeave)

    moduleEditeur ||= import("collab/editor").catch((erreur) => {
      moduleEditeur = null
      console.error("[collab] l'éditeur co-édité n'a pas pu être chargé", erreur)
      if (this.hasErrorTarget) this.errorTarget.hidden = false
    })
    moduleEditeur.then((mod) => {
      if (!mod || this.detruit) return
      this.editeur = mod.monter({
        element: this.editorTarget,
        subjectType: this.subjectTypeValue,
        subjectId: this.subjectIdValue,
        user: { id: this.meValue, name: this.nameValue },
        onLocalChange: () => this.#changed(),
        onStatus: (etat) => this.#etat(etat),
        onSelection: (state) => this.#barre(mod, state)
      })
      this.mod = mod
      // La porte des bancs : piloter l'éditeur par sa VRAIE vue ProseMirror
      // (`view.dispatch`), jamais par des clics synthétiques perdus sous charge.
      this.element.collabNote = this.editeur
      this.#barre(mod, this.editeur.view.state)
    })
  }

  disconnect() {
    clearTimeout(this.timer)
    window.removeEventListener("beforeunload", this.flushOnLeave)
    // De fond : le DOM part (frame rechargée, modale fermée, clone de cache
    // Turbo, navigation). Le serveur tient la garde « ne jamais vider ».
    this.#flush({ background: true })
    this.detruit = true
    this.editeur?.detruire()
    this.editeur = null
    delete this.element.collabNote
  }

  // Les boutons de la barre : data-collab-note-command-param="gras" etc.
  command(event) {
    event.preventDefault()
    this.editeur?.executer(event.params.command)
  }

  #changed() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.#save(), 1500)
  }

  #flush(options = {}) {
    clearTimeout(this.timer)
    this.#save(options)
  }

  #barre(mod, state) {
    if (!this.hasButtonTarget) return
    for (const bouton of this.buttonTargets) {
      const allume = mod.actif(state, bouton.dataset.collabNoteCommandParam)
      bouton.classList.toggle("is-active", allume)
      bouton.setAttribute("aria-pressed", String(allume))
    }
  }

  #etat(etat) {
    if (!this.hasStatusTarget) return
    this.statusTarget.dataset.state = etat
    const libelles = {
      connecting: this.connectingLabelValue,
      offline: this.offlineLabelValue,
      readonly: this.readonlyLabelValue,
      rejected: this.readonlyLabelValue
    }
    if (libelles[etat]) this.statusTarget.textContent = libelles[etat]
    if (etat === "readonly" || etat === "rejected") this.element.dataset.readonly = "true"
  }

  async #save({ background = false } = {}) {
    if (!this.editeur || !this.urlValue) return
    if (this.editeur.provider.readonly) return
    const value = this.editeur.html()
    // Une sauvegarde de fond n'a le droit d'écrire QUE du contenu : le serveur
    // tient la même garde (`AgendaNote.write!`), on lui évite juste l'appel.
    if (background && this.editeur.vide()) return
    if (value === this.lastSent) return

    const body = new FormData()
    body.append("agenda_note[body]", value)
    if (background) body.append("background", "1")

    try {
      const response = await fetch(this.urlValue, {
        method: "PATCH",
        headers: {
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content,
          "Accept": "text/vnd.turbo-stream.html, text/html"
        },
        body,
        credentials: "same-origin",
        keepalive: background
      })
      if (!response.ok) throw new Error(response.status)
      this.lastSent = value
      if (this.hasStatusTarget && this.hasSavedLabelValue && this.statusTarget.dataset.state === "online") {
        this.statusTarget.textContent = this.savedLabelValue
      }
      if (this.hasErrorTarget) this.errorTarget.hidden = true
    } catch {
      if (this.hasErrorTarget) this.errorTarget.hidden = false
    }
  }
}
