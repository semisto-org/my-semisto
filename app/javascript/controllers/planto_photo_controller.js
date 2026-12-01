import { Controller } from "@hotwired/stimulus"

// Planto — une photo externe (Wikimedia / iNaturalist) peut avoir disparu.
// Plutôt qu'une image cassée, on efface proprement la figure et on décrémente
// le compteur de la galerie. Fallback élégant, jamais d'icône brisée.
export default class extends Controller {
  static targets = ["image"]

  failed(event) {
    const figure = event.target.closest("[data-planto-photo-figure]") || event.target
    figure.remove()
    this.dispatch("removed")
  }
}
