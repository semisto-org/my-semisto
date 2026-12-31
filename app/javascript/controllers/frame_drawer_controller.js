import { Controller } from "@hotwired/stimulus"

// Refonte, étape 8 — le tiroir du cadre sur téléphone (`frame/_drawer`).
// Échap le ferme, et il se referme de lui-même avant que Turbo ne mette la page
// en cache : on ne revient jamais sur une page au menu resté ouvert.
export default class extends Controller {
  static targets = ["panel", "button"]

  connect() {
    this.beforeCache = () => this.close()
    document.addEventListener("turbo:before-cache", this.beforeCache)
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.beforeCache)
  }

  open() {
    if (!this.hasPanelTarget) return
    this.panelTarget.classList.remove("hidden")
    this.#state(true)
  }

  close() {
    if (!this.hasPanelTarget) return
    this.panelTarget.classList.add("hidden")
    this.#state(false)
  }

  escape(event) {
    if (event.key === "Escape" && this.hasPanelTarget && !this.panelTarget.classList.contains("hidden")) this.close()
  }

  #state(open) {
    this.buttonTargets.forEach((b) => b.setAttribute("aria-expanded", String(open)))
  }
}
