import { Controller } from "@hotwired/stimulus"

// Page de paiement par lien (/pay/:token) : met le bouton « Payer X € via Y → »
// à jour selon le mode coché, et bloque le double-clic (formulaire hors Turbo — la
// soumission redirige vers checkout.stripe.com, hôte externe).
export default class extends Controller {
  static targets = ["submit"]
  static values = { payVia: String }

  connect() {
    this.refresh()
    this.element.addEventListener("submit", () => {
      setTimeout(() => { if (this.hasSubmitTarget) this.submitTarget.disabled = true }, 0)
    })
  }

  refresh() {
    const chosen = this.element.querySelector("input[name='payment_method']:checked")
    if (!chosen || !this.hasSubmitTarget) return
    this.submitTarget.textContent = this.payViaValue.replace("%{method}", chosen.dataset.methodLabel) + " →"
  }
}
