import { Controller } from "@hotwired/stimulus"

// Modales CGV + politique de confidentialité du formulaire d'inscription. Les liens
// vivent DANS la phrase de consentement (un <p>) mais les <dialog> doivent rester en
// dehors (un <dialog> dans un <p> est refermé par le parseur HTML) — d'où ce
// contrôleur à deux cibles plutôt que deux instances du contrôleur `modal` générique.
export default class extends Controller {
  static targets = ["terms", "privacy"]

  openTerms() {
    this.termsTarget.showModal()
  }

  openPrivacy() {
    this.privacyTarget.showModal()
  }

  close(event) {
    event.target.closest("dialog")?.close()
  }

  backdropClose(event) {
    if (event.target === event.currentTarget) event.currentTarget.close()
  }
}
