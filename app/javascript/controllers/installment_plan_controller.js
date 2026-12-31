import { Controller } from "@hotwired/stimulus"

// Échéancier — l'éditeur des échéances d'une inscription : ajouter une ligne,
// en retirer une, et voir le total se comparer au montant dû pendant qu'on tape.
// Sans JavaScript, les lignes rendues par le serveur restent un formulaire valide.
export default class extends Controller {
  static targets = ["rows", "template", "total"]
  // Les phrases viennent de la vue (i18n) : « Total %{amount} », etc.
  static values = { expected: Number, totalLabel: String, equalLabel: String, dueLabel: String }

  connect() { this.recompute() }

  add() {
    const html = this.templateTarget.innerHTML.replaceAll("INDEX", Date.now().toString())
    this.rowsTarget.insertAdjacentHTML("beforeend", html)
    const rows = this.rowsTarget.querySelectorAll("[data-installment-plan-row]")
    rows[rows.length - 1].querySelector("input")?.focus()
    this.recompute()
  }

  remove(event) {
    const rows = this.rowsTarget.querySelectorAll("[data-installment-plan-row]")
    if (rows.length <= 1) return
    event.target.closest("[data-installment-plan-row]").remove()
    this.recompute()
  }

  recompute() {
    if (!this.hasTotalTarget) return
    const cents = [...this.rowsTarget.querySelectorAll("[data-installment-plan-amount]")]
      .reduce((sum, input) => sum + Math.round((parseFloat(input.value.replace(",", ".")) || 0) * 100), 0)
    const fmt = (c) => (c / 100).toLocaleString("fr-BE", { style: "currency", currency: "EUR" })
    let text = this.totalLabelValue.replace("%{amount}", fmt(cents))
    if (this.expectedValue > 0) {
      text += " · " + (cents === this.expectedValue ? this.equalLabelValue : this.dueLabelValue.replace("%{amount}", fmt(this.expectedValue)))
    }
    this.totalTarget.textContent = text
    this.totalTarget.classList.toggle("text-humus-600", this.expectedValue > 0 && cents !== this.expectedValue)
  }
}
