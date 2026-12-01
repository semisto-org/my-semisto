import { Controller } from "@hotwired/stimulus"

// Bouton « Enregistrer » à 3 états (ISC-278) : normal → « Enregistrement... »
// pendant l'envoi → « Enregistré ! » (vert, coche) après un succès. Le succès est
// détecté au rechargement via le drapeau `saved` (flash de redirection présent).
export default class extends Controller {
  static targets = ["submit", "label", "check"]
  static values = { saving: String, saved: String, default: String, savedFlag: Boolean }

  connect() {
    if (this.savedFlagValue) this.flashSaved()
  }

  submitting() {
    this.submitTarget.disabled = true
    this.labelTarget.textContent = this.savingValue
  }

  flashSaved() {
    this.submitTarget.dataset.saved = "true"
    this.labelTarget.textContent = this.savedValue
    if (this.hasCheckTarget) this.checkTarget.classList.remove("hidden")
    setTimeout(() => {
      this.submitTarget.dataset.saved = "false"
      this.labelTarget.textContent = this.defaultValue
      if (this.hasCheckTarget) this.checkTarget.classList.add("hidden")
    }, 1800)
  }
}
