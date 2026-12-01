import { Controller } from "@hotwired/stimulus"

// ISC-126 — réordonnancement des sous-tâches au glisser. Même forme que
// `tools_reorder_controller` (#50) : on réarrange le DOM au lâcher, puis on
// PATCH l'ordre complet ({ id, position }) pour qu'il survive au rechargement.
// Glisser au bureau ; au doigt, l'ordre se change en éditant la sous-tâche.
export default class extends Controller {
  static targets = ["list", "row"]
  static values = { url: String }

  dragStart(event) {
    this.dragging = event.currentTarget
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox exige une donnée
    requestAnimationFrame(() => this.dragging.classList.add("opacity-40"))
  }

  dragEnd() {
    this.dragging?.classList.remove("opacity-40")
    this.dragging = null
  }

  dragOver(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
  }

  drop(event) {
    event.preventDefault()
    if (!this.dragging || event.currentTarget === this.dragging) return
    const target = event.currentTarget
    const rect = target.getBoundingClientRect()
    const after = event.clientY > rect.top + rect.height / 2
    target.parentNode.insertBefore(this.dragging, after ? target.nextSibling : target)
    this.persist()
  }

  // L'ordre est recalculé depuis le DOM vivant, jamais deviné côté serveur.
  persist() {
    if (!this.urlValue) return
    const order = this.rowTargets.map((row, position) => ({ id: Number(row.dataset.key), position }))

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
