import { Controller } from "@hotwired/stimulus"

// Disclosure natif (<details>) — permet à un bouton « Annuler » interne de replier
// la section (formulaire d'édition du trajet, boîte « Contacter »). Robuste : si le
// JS ne charge pas, l'utilisateur replie via le <summary>.
export default class extends Controller {
  close() {
    const details = this.element.closest("details")
    if (details) details.open = false
  }
}
