import { Controller } from "@hotwired/stimulus"
import { refuserDeVider, valeurDeLEditeur } from "autosave_guard"

// Le bloc-notes « Mes notes » — sauvegarde CONTINUE, comme chez eux : on tape,
// c'est enregistré ; on rouvre, on retrouve. Aucun bouton.
//
// Trois moments d'écriture, du plus courant au plus rare :
//   1. la frappe — `lexxy:change`, débattu à 800 ms : une pause de respiration,
//      pas une requête par caractère ;
//   2. la fermeture du panneau (`toggle` du <details> parent) — immédiate ;
//   3. la navigation (`turbo:before-visit`, `beforeunload`) — immédiate et en
//      `keepalive`, pour que la requête survive à la page qui la porte.
//
// `lexxy:change` ne part QUE sur une édition réelle (le chargement initial est
// émis avec `suppressEvent` côté Lexxy), et on ne renvoie jamais deux fois la
// même valeur : `lastSent` fait foi.
//
// En échec réseau, un bandeau se montre et la valeur reste due : la prochaine
// frappe ou fermeture retente. Pas de « Enregistré » affiché en continu — chez
// eux le pad se tait tant que tout va bien.
//
// Lexxy est importé DYNAMIQUEMENT, comme sur le chat (chat_editor_controller.js,
// qui porte le pourquoi : 612 Ko hors du bootstrap, et un import qui échoue ne
// coûte que l'éditeur, jamais tout Stimulus). Mémorisé au niveau du module : le
// panneau et la page pleine ne le paient qu'une fois.
let lexxy = null

export default class extends Controller {
  static values = { url: String }
  static targets = [ "error" ]

  connect() {
    lexxy ||= import("lexxy").catch((erreur) => {
      lexxy = null
      console.error("[notes] Lexxy n'a pas pu être chargé — le pad reste inerte", erreur)
    })

    this.lastSent = null
    this.timer = null
    // #1173 (ISC-1094) — le même drapeau que `meeting_notes_controller.js` :
    // tant que personne n'a tapé, un champ vide est un éditeur pas prêt.
    this.touched = false

    this.flushOnVisit = () => this.#flush({ background: true })
    this.flushOnLeave = () => this.#flush({ keepalive: true, background: true })
    document.addEventListener("turbo:before-visit", this.flushOnVisit)
    window.addEventListener("beforeunload", this.flushOnLeave)

    this.details = this.element.closest("details")
    if (this.details) {
      // FERMER LE PANNEAU est un geste humain, pas une sauvegarde de fond : on
      // vient de refermer sur ce qu'on a écrit, y compris pour l'avoir vidé.
      this.flushOnClose = () => { if (!this.details.open) this.#flush() }
      this.details.addEventListener("toggle", this.flushOnClose)
    }
  }

  disconnect() {
    this.#flush({ keepalive: true, background: true })
    document.removeEventListener("turbo:before-visit", this.flushOnVisit)
    window.removeEventListener("beforeunload", this.flushOnLeave)
    this.details?.removeEventListener("toggle", this.flushOnClose)
  }

  changed() {
    this.touched = true
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.#save(), 800)
  }

  // L'onglet est en train d'être supprimé (notes_tabs_controller#discard) :
  // plus aucune écriture, la note n'existera plus.
  discard() {
    this.discarded = true
    clearTimeout(this.timer)
  }

  #flush(options = {}) {
    clearTimeout(this.timer)
    this.#save(options)
  }

  // #1173 (ISC-1094) — LES TROIS GARDES du module partagé (`autosave_guard.js`).
  // Le patron de ce contrôleur est celui que `meeting_notes_controller.js` a
  // recopié ; le défaut y dormait donc à l'identique, et il s'y corrige au même
  // endroit. Un garde-fou recopié est un garde-fou qui diverge.
  async #save({ keepalive = false, background = false } = {}) {
    if (this.discarded) return
    const value = valeurDeLEditeur(this.element)
    if (value === null) return
    if (value === this.lastSent) return
    if (refuserDeVider({ value, background, touched: this.touched })) return

    const body = new FormData()
    body.append("note[body]", value)

    try {
      const response = await fetch(this.urlValue, {
        method: "PATCH",
        headers: {
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content,
          "Accept": "text/vnd.turbo-stream.html, text/html"
        },
        body,
        keepalive
      })
      if (!response.ok) throw new Error(response.status)
      this.lastSent = value
      if (this.hasErrorTarget) this.errorTarget.hidden = true
    } catch {
      // La valeur reste ≠ lastSent : la prochaine frappe ou fermeture retente.
      if (this.hasErrorTarget) this.errorTarget.hidden = false
    }
  }
}
