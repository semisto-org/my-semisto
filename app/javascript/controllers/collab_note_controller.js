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
let editorModule = null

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
    this.destroyed = false
    this.flushOnLeave = () => this.#flush({ background: true })
    window.addEventListener("beforeunload", this.flushOnLeave)

    editorModule ||= import("collab/editor").catch((error) => {
      editorModule = null
      console.error("[collab] l'éditeur co-édité n'a pas pu être chargé", error)
      if (this.hasErrorTarget) this.errorTarget.hidden = false
    })
    editorModule.then((mod) => {
      if (!mod || this.destroyed) return
      this.editor = mod.mount({
        element: this.editorTarget,
        subjectType: this.subjectTypeValue,
        subjectId: this.subjectIdValue,
        user: { id: this.meValue, name: this.nameValue },
        onLocalChange: () => this.#changed(),
        onStatus: (state) => this.#state(state),
        onSelection: (state) => this.#bar(mod, state)
      })
      this.mod = mod
      // La porte des bancs : piloter l'éditeur par sa VRAIE vue ProseMirror
      // (`view.dispatch`), jamais par des clics synthétiques perdus sous charge.
      this.element.collabNote = this.editor
      this.#bar(mod, this.editor.view.state)
    })
  }

  disconnect() {
    clearTimeout(this.timer)
    window.removeEventListener("beforeunload", this.flushOnLeave)
    // De fond : le DOM part (frame rechargée, modale fermée, clone de cache
    // Turbo, navigation). Le serveur tient la garde « ne jamais vider ».
    this.#flush({ background: true })
    this.destroyed = true
    this.editor?.destroy()
    this.editor = null
    delete this.element.collabNote
  }

  // Les boutons de la barre : data-collab-note-command-param="bold" etc.
  command(event) {
    event.preventDefault()
    this.editor?.run(event.params.command)
  }

  #changed() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.#save(), 1500)
  }

  #flush(options = {}) {
    clearTimeout(this.timer)
    this.#save(options)
  }

  #bar(mod, state) {
    if (!this.hasButtonTarget) return
    for (const button of this.buttonTargets) {
      const lit = mod.isActive(state, button.dataset.collabNoteCommandParam)
      button.classList.toggle("is-active", lit)
      button.setAttribute("aria-pressed", String(lit))
    }
  }

  #state(state) {
    if (!this.hasStatusTarget) return
    this.statusTarget.dataset.state = state
    const labels = {
      connecting: this.connectingLabelValue,
      offline: this.offlineLabelValue,
      readonly: this.readonlyLabelValue,
      rejected: this.readonlyLabelValue
    }
    if (labels[state]) this.statusTarget.textContent = labels[state]
    if (state === "readonly" || state === "rejected") this.element.dataset.readonly = "true"
  }

  async #save({ background = false } = {}) {
    if (!this.editor || !this.urlValue) return
    if (this.editor.provider.readonly) return
    const value = this.editor.html()
    // Une sauvegarde de fond n'a le droit d'écrire QUE du contenu : le serveur
    // tient la même garde (`AgendaNote.write!`), on lui évite juste l'appel.
    if (background && this.editor.empty()) return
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
