import { Controller } from "@hotwired/stimulus"

// Photo de fiche plante (pépinière) — les images viennent de plateformes EXTERNES
// (URL, pas d'ActiveStorage) : une URL peut casser sans prévenir. Au premier échec
// de chargement, on bascule UNE fois sur la silhouette de l'espèce si elle existe
// (et on retire l'attribution de la photo cassée, qui ne crédite plus rien) ; sans
// silhouette, on retire le cadre entier pour révéler le dégradé de repli dessous.
// Jamais de boucle : un seul essai de repli (`used`).
export default class extends Controller {
  static values = { fallback: String }

  onError(event) {
    const img = event.currentTarget
    const frame = img.closest("[data-photo-frame]")

    if (this.hasFallbackValue && this.fallbackValue && !this.used) {
      this.used = true
      img.src = this.fallbackValue
      img.classList.remove("object-cover")
      img.classList.add("object-contain", "my-photo-silhouette")
      frame?.querySelector("[data-photo-credit]")?.remove()
      return
    }

    ;(frame || img).remove()
  }
}
