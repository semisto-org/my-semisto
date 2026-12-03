import { Controller } from "@hotwired/stimulus"

// Comptoir — saisie de vente rapide : recalcule les totaux de ligne et le total
// TTC de la vente à chaque changement de quantité. Prix en cents (data-price-cents).
export default class extends Controller {
  static targets = ["qty", "line", "total"]

  connect() {
    this.recompute()
  }

  recompute() {
    let totalCents = 0
    this.qtyTargets.forEach((input, i) => {
      const qty = parseInt(input.value, 10) || 0
      const price = parseInt(input.dataset.priceCents, 10) || 0
      const lineCents = qty * price
      totalCents += lineCents
      const line = this.lineTargets[i]
      if (line) line.textContent = qty > 0 ? this.format(lineCents) : "–"
    })
    if (this.hasTotalTarget) this.totalTarget.textContent = this.format(totalCents)
  }

  // cents entiers → « 1 234,56 € » (format FR/BE).
  format(cents) {
    return (
      (cents / 100)
        .toFixed(2)
        .replace(".", ",")
        .replace(/\B(?=(\d{3})+(?!\d))/g, " ") + " €"
    )
  }
}
