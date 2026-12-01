import { Controller } from "@hotwired/stimulus"

// #254 — Fallback universel d'avatar. Quand l'image échoue au chargement (blob
// ActiveStorage absent du disque → 404/500), on retire le <img> (donc aucune
// nouvelle requête réseau, pas de boucle de retry) et on révèle la pastille
// d'initiales déjà rendue en dessous — même rendu que le fallback serveur.
export default class extends Controller {
  static targets = ["image", "fallback"]

  failed() {
    if (this.hasImageTarget) this.imageTarget.remove()
    if (this.hasFallbackTarget) this.fallbackTarget.hidden = false
  }
}
