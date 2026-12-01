import { Controller } from "@hotwired/stimulus"

// Card drag-and-drop between/within columns and onto the Not Now / Done rails
// (ISC-128). Reuses each card's move form + a hidden position field; the server
// persists column + position and Turbo re-renders the board. Hovering a valid
// drop zone highlights it (is-drag-over) so the target is obvious. Desktop drag;
// the "Move along to…" selector covers touch.
export default class extends Controller {
  static targets = ["card", "column"]

  start(event) {
    this.dragging = event.currentTarget
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox requires data to be set
    requestAnimationFrame(() => this.dragging.classList.add("opacity-40"))
  }

  end() {
    this.dragging?.classList.remove("opacity-40")
    this.dragging = null
    this.clearHighlights()
  }

  over(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    event.currentTarget.classList.add("is-drag-over")
    // Sous le filet « En pause » ? On le dit avant le lâcher (ISC-129).
    const hold = event.currentTarget.querySelector("[data-card-drag-hold]")
    if (hold) hold.classList.toggle("is-drag-over", this.dropsOnHold(event, event.currentTarget))
  }

  leave(event) {
    // dragleave also fires when the pointer enters a child — only clear on a real exit.
    if (!event.currentTarget.contains(event.relatedTarget)) {
      event.currentTarget.classList.remove("is-drag-over")
    }
  }

  drop(event) {
    event.preventDefault()
    this.clearHighlights()
    if (!this.dragging) return
    const column = event.currentTarget
    const form = this.dragging.querySelector("form[data-move]")
    if (!form) return
    const hold = this.dropsOnHold(event, column)
    // « <id>:hold » range la carte sous le filet de sa colonne (ISC-129) ; l'id nu
    // la remet au-dessus, ce qui lève la pause côté serveur.
    form.querySelector('[name="card[card_column_id]"]').value =
      hold ? `${column.dataset.columnId}:hold` : column.dataset.columnId
    // La position n'ordonne que les cartes actives — une carte en pause garde la sienne.
    const list = column.querySelector("[data-card-drag-cards]")
    const others = this.cardTargets.filter((c) => c !== this.dragging && (list || column).contains(c))
    form.querySelector('[name="card[position]"]').value = hold ? "" : this.indexFor(event.clientY, others)
    form.requestSubmit()
  }

  // Le lâcher tombe-t-il sous le filet « En pause » de cette colonne ?
  dropsOnHold(event, column) {
    const separator = column.querySelector("[data-card-drag-separator]")
    return !!separator && event.clientY >= separator.getBoundingClientRect().top
  }

  clearHighlights() {
    this.columnTargets.forEach((t) => t.classList.remove("is-drag-over"))
    this.element.querySelectorAll("[data-card-drag-hold]").forEach((t) => t.classList.remove("is-drag-over"))
  }

  indexFor(y, cards) {
    for (let i = 0; i < cards.length; i++) {
      const rect = cards[i].getBoundingClientRect()
      if (y < rect.top + rect.height / 2) return i
    }
    return cards.length
  }
}
