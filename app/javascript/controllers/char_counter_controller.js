import { Controller } from "@hotwired/stimulus"

// ISC-1158 (#1184) — LE COMPTEUR D'UN CHAMP À MINIMUM.
//
// Le champ « Pourquoi pas ? » exige vingt caractères. Sans compteur, on
// découvre le seuil en se faisant refuser — et l'on ne sait même pas de combien
// on est loin. Ici le chiffre bouge sous le champ, et il passe en rouge tant
// qu'on n'y est pas.
//
// LA GARDE RESTE AU MODÈLE (`BuilderRequest::ReasonRequired`). Ce contrôleur
// n'empêche rien : il informe. `minlength` sur le champ fait le reste côté
// navigateur, et le serveur ne croit ni l'un ni l'autre.
export default class extends Controller {
  static targets = ["field", "output"]
  static values = { min: Number }

  connect() {
    this.count()
  }

  count() {
    if (!this.hasFieldTarget || !this.hasOutputTarget) return

    const longueur = this.fieldTarget.value.trim().length
    this.outputTarget.textContent = `${longueur} / ${this.minValue}`
    this.outputTarget.classList.toggle("text-danger-600", longueur < this.minValue)
    this.outputTarget.classList.toggle("text-loam-500", longueur >= this.minValue)
  }
}
