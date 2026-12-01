import { Controller } from "@hotwired/stimulus"

// Planto — édition d'UNE cellule (dans un Turbo Frame). Pour les champs à menu
// (select / booléen / association / note), choisir une valeur soumet aussitôt
// le formulaire ; les champs texte se valident au bouton ✓ ou à la touche
// Entrée (soumission implicite du form). Échap annule — le réflexe tableur.
export default class extends Controller {
  static targets = ["field", "cancel"]

  submit() {
    this.element.requestSubmit()
  }

  // Échap → retour de la cellule en lecture, sans sauver (clic du lien annuler,
  // qui recharge le frame en mode=read).
  cancel(event) {
    event.preventDefault()
    if (this.hasCancelTarget) this.cancelTarget.click()
  }
}
