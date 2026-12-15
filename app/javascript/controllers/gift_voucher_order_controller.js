import { Controller } from "@hotwired/stimulus"

// 2026-12-15 : commande entreprise de bons-cadeaux. Recalcule, pendant la
// saisie, le nombre de bons et le total (remise du palier comprise). Ce n'est
// qu'un aperçu : le serveur recalcule tout depuis les types de bon.
export default class extends Controller {
  static targets = ["quantity", "count", "total", "discount"]
  static values = { threshold: Number, percent: Number, empty: String, one: String, many: String }

  connect() { this.refresh() }

  refresh() {
    let count = 0
    let gross = 0
    this.quantityTargets.forEach((input) => {
      const quantity = Math.max(parseInt(input.value, 10) || 0, 0)
      count += quantity
      gross += quantity * parseInt(input.dataset.price, 10)
    })
    const discounted = this.thresholdValue > 0 && count >= this.thresholdValue
    const total = discounted
      ? this.quantityTargets.reduce((sum, input) => {
          const quantity = Math.max(parseInt(input.value, 10) || 0, 0)
          return sum + quantity * Math.round(parseInt(input.dataset.price, 10) * (100 - this.percentValue) / 100)
        }, 0)
      : gross
    this.countTarget.textContent = count === 0 ? this.emptyValue
      : (count === 1 ? this.oneValue : this.manyValue.replace("%{count}", count))
    this.totalTarget.textContent = this.euros(total)
    this.discountTarget.classList.toggle("hidden", !discounted)
  }

  euros(cents) {
    return new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR" }).format(cents / 100)
  }
}
