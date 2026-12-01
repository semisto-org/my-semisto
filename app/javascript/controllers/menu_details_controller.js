import { Controller } from "@hotwired/stimulus"

// Administratif façon Stripe (2026-10-20) — un menu en <details> (sélecteur de
// structure, « Créer ») qui se referme comme un vrai menu : clic dehors ou
// Échap. Sans JS, le <details> s'ouvre et se ferme toujours au clic.
export default class extends Controller {
  connect() {
    this.dehors = (event) => { if (!this.element.contains(event.target)) this.element.open = false }
    this.echap = (event) => { if (event.key === "Escape") this.element.open = false }
  }

  disconnect() { this.ecouter(false) }

  toggle() { this.ecouter(this.element.open) }

  ecouter(oui) {
    const geste = oui ? "addEventListener" : "removeEventListener"
    document[geste]("click", this.dehors)
    document[geste]("keydown", this.echap)
  }
}
