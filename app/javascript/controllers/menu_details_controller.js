import { Controller } from "@hotwired/stimulus"

// Administratif façon Stripe (2026-10-20) — un menu en <details> (sélecteur de
// structure, « Créer ») qui se referme comme un vrai menu : clic dehors ou
// Échap. Sans JS, le <details> s'ouvre et se ferme toujours au clic.
export default class extends Controller {
  connect() {
    this.outside = (event) => { if (!this.element.contains(event.target)) this.element.open = false }
    this.escape = (event) => { if (event.key === "Escape") this.element.open = false }
  }

  disconnect() { this.listen(false) }

  toggle() { this.listen(this.element.open) }

  listen(yes) {
    const gesture = yes ? "addEventListener" : "removeEventListener"
    document[gesture]("click", this.outside)
    document[gesture]("keydown", this.escape)
  }
}
