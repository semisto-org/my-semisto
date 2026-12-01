import { Controller } from "@hotwired/stimulus"

// Menu mobile du portail My Semisto — bascule le panneau overlay. Léger : pas de
// dépendance, juste un toggle de classe `hidden` + l'état aria-expanded.
export default class extends Controller {
  static targets = ["panel", "button"]

  toggle() {
    if (!this.hasPanelTarget) return
    const hidden = this.panelTarget.classList.toggle("hidden")
    this.#setExpanded(!hidden)
  }

  open() {
    if (this.hasPanelTarget) this.panelTarget.classList.remove("hidden")
    this.#setExpanded(true)
  }

  close() {
    if (this.hasPanelTarget) this.panelTarget.classList.add("hidden")
    this.#setExpanded(false)
  }

  #setExpanded(value) {
    if (this.hasButtonTarget) this.buttonTarget.setAttribute("aria-expanded", String(value))
  }
}
