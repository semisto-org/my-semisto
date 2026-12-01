import { Controller } from "@hotwired/stimulus"

// ISC-362 — réordonnancement des colonnes DE TRAVAIL (décision Michael 2026-07-29 ;
// écart assumé à l'article 1063, qui ne documente pas ce geste). Même forme que
// `tools_reorder_controller` (#50) : on réarrange le DOM au lâcher, puis on PATCH
// l'ordre complet, que le serveur reconstruit avec Triage épinglé en tête.
//
// La saisie part de la POIGNÉE de l'en-tête, jamais du corps de la colonne : sans
// ça, glisser une carte et glisser sa colonne se confondraient (la colonne est
// déjà une zone de dépôt de cartes, ISC-128).
export default class extends Controller {
  static targets = ["column", "handle"]
  static values = { url: String }

  dragStart(event) {
    this.dragging = event.currentTarget.closest('[data-column-reorder-target="column"]')
    if (!this.dragging) return
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox exige une donnée
    // Marque le glisser en cours pour que `card-drag` ne le prenne pas pour une carte.
    this.element.dataset.columnDragging = "true"
    requestAnimationFrame(() => this.dragging.classList.add("opacity-40"))
  }

  dragEnd() {
    this.dragging?.classList.remove("opacity-40")
    this.dragging = null
    delete this.element.dataset.columnDragging
  }

  // Survol/lâcher sur une AUTRE colonne : on insère avant ou après selon le côté.
  dragOver(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
  }

  drop(event) {
    if (!this.dragging) return
    const target = event.currentTarget.closest('[data-column-reorder-target="column"]')
    if (!target || target === this.dragging) return
    event.preventDefault()
    event.stopPropagation() // ne pas laisser `card-drag` traiter aussi ce lâcher
    const rect = target.getBoundingClientRect()
    const after = event.clientX > rect.left + rect.width / 2
    target.parentNode.insertBefore(this.dragging, after ? target.nextSibling : target)
    this.persist()
  }

  // L'ordre est recalculé depuis le DOM vivant ; le serveur remet Triage devant.
  persist() {
    if (!this.urlValue) return
    const order = this.columnTargets.map((column, position) => ({
      id: Number(column.dataset.columnId),
      position
    }))

    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content,
        Accept: "application/json"
      },
      body: JSON.stringify({ order }),
      credentials: "same-origin"
    })
  }
}
