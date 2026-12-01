import { Controller } from "@hotwired/stimulus"

// Position de la ville sur la carte de l'annuaire (ISC-278).
// 2026-11-04 (Michael) — plus de bouton « Géolocaliser » : le serveur calcule
// la position tout seul à l'enregistrement (CityGeocoder). Ce contrôleur ne
// fait plus qu'une chose : quand la ville change, effacer l'ancienne position
// (devenue fausse), pour que l'enregistrement recalcule la nouvelle.
export default class extends Controller {
  static targets = ["city", "lat", "lng", "saved"]

  cityChanged() {
    this.latTarget.value = ""
    this.lngTarget.value = ""
    this.savedTarget.classList.add("hidden")
  }
}
