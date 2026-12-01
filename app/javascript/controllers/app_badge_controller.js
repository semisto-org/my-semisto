import { Controller } from "@hotwired/stimulus"

// La pastille de l'icône de l'app installée (Dock du Mac, écran d'accueil de
// l'iPhone) : Badging API. Hors de l'app installée, ou sur un navigateur qui ne
// la connaît pas, l'appel n'existe pas ou ne fait rien — on ne le teste pas
// au-delà de sa présence.
export default class extends Controller {
  static values = { count: Number }

  // Appelé aussi au montage (Stimulus le fait pour toute valeur présente).
  countValueChanged() {
    this.apply()
  }

  apply() {
    if (!("setAppBadge" in navigator)) return
    const action = this.countValue > 0 ? navigator.setAppBadge(this.countValue) : navigator.clearAppBadge()
    action?.catch?.(() => {})
  }
}
