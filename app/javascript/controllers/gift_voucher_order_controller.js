import { Controller } from "@hotwired/stimulus"

// 2026-12-15 : commande entreprise de bons-cadeaux. Recalcule, pendant la
// saisie, le nombre de bons et le total (remise du palier comprise). Ce n'est
// qu'un aperçu : le serveur recalcule tout depuis les types de bon.
export default class extends Controller {
  static targets = ["quantity", "count", "net", "vat", "total", "discount"]
  static values = { threshold: Number, percent: Number, empty: String, one: String, many: String }

  connect() { this.refresh() }

  refresh() {
    let count = 0
    this.quantityTargets.forEach((input) => {
      const quantity = Math.max(parseInt(input.value, 10) || 0, 0)
      count += quantity
    })
    const discounted = this.thresholdValue > 0 && count >= this.thresholdValue
    // Les prix sont TVAC ; comme la facture en prix TTC, le HT se tire du TVAC
    // de chaque taux (HT = TVAC / (1 + taux), arrondi au cent).
    const byRate = {}
    this.quantityTargets.forEach((input) => {
      const quantity = Math.max(parseInt(input.value, 10) || 0, 0)
      const price = parseInt(input.dataset.price, 10)
      const unit = discounted ? Math.round(price * (100 - this.percentValue) / 100) : price
      const rate = parseFloat(input.dataset.vatRate) || 0
      byRate[rate] = (byRate[rate] || 0) + quantity * unit
    })
    let total = 0
    let net = 0
    Object.entries(byRate).forEach(([rate, grossCents]) => {
      total += grossCents
      net += Math.round(grossCents / (1 + parseFloat(rate) / 100))
    })
    this.countTarget.textContent = count === 0 ? this.emptyValue
      : (count === 1 ? this.oneValue : this.manyValue.replace("%{count}", count))
    this.netTarget.textContent = this.euros(net)
    this.vatTarget.textContent = this.euros(total - net)
    this.totalTarget.textContent = this.euros(total)
    this.discountTarget.classList.toggle("hidden", !discounted)
  }

  euros(cents) {
    return new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR" }).format(cents / 100)
  }
}
