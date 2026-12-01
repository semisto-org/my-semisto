import { Controller } from "@hotwired/stimulus"

// Refonte, étape 8 — le tiroir du cadre sur téléphone (`cadre/_tiroir`).
// Échap le ferme, et il se referme de lui-même avant que Turbo ne mette la page
// en cache : on ne revient jamais sur une page au menu resté ouvert.
export default class extends Controller {
  static targets = ["panneau", "bouton"]

  connect() {
    this.avantCache = () => this.fermer()
    document.addEventListener("turbo:before-cache", this.avantCache)
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.avantCache)
  }

  ouvrir() {
    if (!this.hasPanneauTarget) return
    this.panneauTarget.classList.remove("hidden")
    this.#etat(true)
  }

  fermer() {
    if (!this.hasPanneauTarget) return
    this.panneauTarget.classList.add("hidden")
    this.#etat(false)
  }

  echap(event) {
    if (event.key === "Escape" && this.hasPanneauTarget && !this.panneauTarget.classList.contains("hidden")) this.fermer()
  }

  #etat(ouvert) {
    this.boutonTargets.forEach((b) => b.setAttribute("aria-expanded", String(ouvert)))
  }
}
