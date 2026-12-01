import { Controller } from "@hotwired/stimulus"

// Comptoir — CORRIGER une vente : total de chaque ligne (quantité × prix TTC),
// ventilation par taux (HTVA, TVA) et total TTC en direct ; ajouter un produit
// ou une ligne libre depuis le gabarit, retirer une ligne. Le serveur refait le
// même calcul (VatSplit : HT = TTC / (1 + taux), TVA = TTC − HT).
export default class extends Controller {
  static targets = ["rows", "row", "template", "breakdown", "total"]

  connect() {
    this.recompute()
  }

  addProduct(event) {
    const option = event.target.selectedOptions[0]
    if (!option || option.value === "") return
    this.addRow({ product: option.value, name: option.dataset.name, price: option.dataset.price, rate: option.dataset.rate })
    event.target.value = ""
  }

  addFree() {
    const row = this.addRow({})
    row.querySelector('[data-field="name"]')?.focus()
  }

  addRow({ product = "", name = "", price = "", rate = null }) {
    const html = this.templateTarget.innerHTML.replaceAll("NEW_INDEX", `${Date.now()}${Math.floor(Math.random() * 1000)}`)
    this.rowsTarget.insertAdjacentHTML("beforeend", html)
    const row = this.rowsTarget.lastElementChild
    this.field(row, "product").value = product
    this.field(row, "name").value = name
    this.field(row, "price").value = price
    if (rate !== null) this.field(row, "rate").value = rate
    this.recompute()
    return row
  }

  remove(event) {
    const row = event.target.closest("tr")
    const id = row.querySelector('input[name$="[id]"]')
    if (id) {
      this.field(row, "destroy").value = "1"
      row.hidden = true
      row.querySelectorAll("[required]").forEach((input) => input.removeAttribute("required"))
    } else {
      row.remove()
    }
    this.recompute()
  }

  recompute() {
    const groups = new Map()
    let total = 0
    this.rowTargets.forEach((row) => {
      if (row.hidden) return
      const cents = this.quantity(row) * this.priceCents(row)
      const out = this.field(row, "total")
      if (out) out.textContent = this.format(cents)
      const rate = this.field(row, "rate")?.value || "0"
      groups.set(rate, (groups.get(rate) || 0) + cents)
      total += cents
    })
    if (this.hasTotalTarget) this.totalTarget.textContent = this.format(total)
    if (this.hasBreakdownTarget) this.breakdownTarget.innerHTML = this.breakdownHtml(groups)
  }

  breakdownHtml(groups) {
    return [...groups.entries()]
      .sort(([a], [b]) => (parseFloat(a) || 0) - (parseFloat(b) || 0))
      .map(([rate, gross]) => {
        const pct = parseFloat(rate.replace(",", "."))
        const net = Number.isFinite(pct) ? Math.round(gross / (1 + pct / 100)) : gross
        const option = this.templateTarget.content.querySelector(`[data-field="rate"] option[value="${CSS.escape(rate)}"]`)
        const label = option?.textContent || rate
        return `<div class="flex justify-between gap-6"><dt>${this.escape(label)} · ${this.element.dataset.htLabel || "HTVA"} ${this.format(net)}</dt>` +
          `<dd>${this.element.dataset.vatLabel || "TVA"} ${this.format(gross - net)}</dd></div>`
      })
      .join("")
  }

  field(row, name) {
    return row.querySelector(`[data-field="${name}"]`)
  }

  quantity(row) {
    return parseInt(this.field(row, "qty")?.value, 10) || 0
  }

  priceCents(row) {
    const raw = (this.field(row, "price")?.value || "").replace(/\s/g, "").replace(",", ".")
    const value = parseFloat(raw)
    return Number.isFinite(value) ? Math.round(value * 100) : 0
  }

  escape(text) {
    const span = document.createElement("span")
    span.textContent = text
    return span.innerHTML
  }

  // cents entiers → « 1 234,56 € » (format FR/BE).
  format(cents) {
    return (
      (cents / 100)
        .toFixed(2)
        .replace(".", ",")
        .replace(/\B(?=(\d{3})+(?!\d))/g, " ") + " €"
    )
  }
}
