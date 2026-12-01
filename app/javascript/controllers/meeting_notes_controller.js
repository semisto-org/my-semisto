import { Controller } from "@hotwired/stimulus"
import { refuserDeVider, valeurDeLEditeur } from "autosave_guard"

// T4 Réunions (ISC-812) — la section notes de la page d'événement. Deux gestes :
//
//   1. SAUVEGARDER MA note à la volée — même patron que le bloc-notes de la
//      barre du bas (notes_pad_controller.js, qui porte le pourquoi complet) :
//      `lexxy:change` débattu à 800 ms, flush immédiat à la navigation
//      (`turbo:before-visit`, `beforeunload` en keepalive), jamais deux fois la
//      même valeur (`lastSent` fait foi). En échec réseau, un bandeau se montre
//      et la valeur reste due — la prochaine frappe retente. Sur un succès, la
//      ligne d'état passe à « Enregistré à l'instant » : le mockup montre cet
//      accusé, contrairement au pad qui se tait.
//
//   2. OUVRIR la modale d'une autre prise de notes — les lignes vivent dans le
//      HTML DIFFUSÉ (user-agnostique), leur clic remonte ici par data-action ;
//      la modale, elle, vit hors de la cible de liste avec son propre
//      contrôleur `modal` (animations, Échap, backdrop), qu'on pilote.
//
// Lexxy lui-même est chargé par `rich-editor` (le partial partagé) — rien à
// importer ici.
export default class extends Controller {
  static values = { url: String, savedLabel: String }
  static targets = ["status", "error", "mine"]

  connect() {
    this.lastSent = null
    this.timer = null
    // #1173 (ISC-1093) — « quelqu'un a-t-il TAPÉ ? ». Tant que la réponse est
    // non, un champ qui se lit vide n'est pas une note effacée : c'est un
    // éditeur qui n'est pas prêt. Le drapeau vit sur le contrôleur, donc il
    // meurt avec lui — un clone de cache repart toujours de `false`.
    this.touched = false
    this.flushOnVisit = () => this.#flush({ background: true })
    this.flushOnLeave = () => this.#flush({ keepalive: true, background: true })
    document.addEventListener("turbo:before-visit", this.flushOnVisit)
    window.addEventListener("beforeunload", this.flushOnLeave)
  }

  disconnect() {
    this.#flush({ keepalive: true, background: true })
    document.removeEventListener("turbo:before-visit", this.flushOnVisit)
    window.removeEventListener("beforeunload", this.flushOnLeave)
  }

  changed() {
    this.touched = true
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.#save(), 800)
  }

  // ISC-1048 (#1162) — APRÈS UN IMPORT WORD, le serveur a remplacé le wrapper
  // « Mes notes » par un éditeur déjà rempli. Ce contrôleur, lui, vit sur la
  // SECTION : il survit au remplacement, et son `lastSent` parle encore de
  // l'ancien contenu. Il faut donc le reprendre sur ce qui vient d'arriver —
  // sinon la première frappe qui suit renverrait tout le document importé pour
  // rien, et une sauvegarde en vol pourrait réécrire l'ancien texte par-dessus
  // le nouveau.
  //
  // `mineTargetConnected` est LE crochet qui voit le remplacement Turbo (un
  // `connect()` ne rejouerait pas : l'élément du contrôleur n'a pas bougé). Le
  // flag `data-meeting-notes-imported` distingue le rendu d'import du rendu
  // ordinaire de la page. `<lexxy-editor>` est un custom element : il n'a pas
  // forcément été promu à l'instant où le nœud entre dans le DOM, d'où
  // l'attente en frames — BORNÉE, jamais une boucle infinie.
  mineTargetConnected(element) {
    if (element.dataset.meetingNotesImported !== "true") return

    clearTimeout(this.timer)
    let restant = 120
    const adopter = () => {
      const editor = element.querySelector("lexxy-editor")
      const value = editor?.value
      if (typeof value === "string") {
        this.lastSent = value
        return
      }
      if (restant-- > 0) requestAnimationFrame(adopter)
    }
    requestAnimationFrame(adopter)
  }

  open(event) {
    const wrapper = document.getElementById(`modal_meeting_note_${event.params.id}`)
    if (!wrapper) return
    const modal = this.application.getControllerForElementAndIdentifier(wrapper, "modal")
    if (modal) modal.open()
    else wrapper.querySelector("dialog")?.showModal()
  }

  #flush(options = {}) {
    clearTimeout(this.timer)
    this.#save(options)
  }

  // #1173 (ISC-1093) — LES TROIS GARDES, mot pour mot celles du module partagé
  // (`autosave_guard.js`, qui porte le pourquoi complet) :
  //   1. l'éditeur non hydraté rend `null` et fait SORTIR — l'absence de valeur
  //      n'est pas une chaîne vide ;
  //   2. une sauvegarde de FOND (`disconnect()`, `beforeunload`,
  //      `turbo:before-visit`) n'a le droit d'écrire QUE du contenu ;
  //   3. tant que personne n'a tapé, un champ vide est un champ pas prêt.
  async #save({ keepalive = false, background = false } = {}) {
    const value = valeurDeLEditeur(this.element)
    if (value === null) return
    if (value === this.lastSent) return
    if (refuserDeVider({ value, background, touched: this.touched })) return

    const body = new FormData()
    body.append("meeting_note[body]", value)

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
      if (this.hasStatusTarget && this.hasSavedLabelValue) this.statusTarget.textContent = this.savedLabelValue
      if (this.hasErrorTarget) this.errorTarget.hidden = true
    } catch {
      // La valeur reste ≠ lastSent : la prochaine frappe ou fermeture retente.
      if (this.hasErrorTarget) this.errorTarget.hidden = false
    }
  }
}
