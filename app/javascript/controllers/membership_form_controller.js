import { Controller } from "@hotwired/stimulus"

// Page d'adhésion (/join/:hub) : le bouton dit ce qui va se passer — « Adhérer
// et payer 40 € via Bancontact → » — selon le niveau ET le mode cochés, et le
// double-clic est bloqué (formulaire hors Turbo : la soumission redirige vers
// checkout.stripe.com, hôte externe).
export default class extends Controller {
  static targets = ["submit"]
  static values = { label: String }

  connect() {
    this.refresh()
    this.element.addEventListener("submit", () => {
      setTimeout(() => { if (this.hasSubmitTarget) this.submitTarget.disabled = true }, 0)
    })
  }

  refresh() {
    const level = this.element.querySelector("input[data-amount]:checked")
    const method = this.element.querySelector("input[data-method-label]:checked")
    if (!level || !this.hasSubmitTarget) return
    let label = this.labelValue.replace("%{amount}", level.dataset.amount)
    label = label.replace("%{method}", method ? method.dataset.methodLabel : "")
    this.submitTarget.textContent = label + " →"
  }
}
