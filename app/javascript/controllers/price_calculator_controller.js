import { Controller } from "@hotwired/stimulus"

// Calcul du prix d'une activité Academy (2026-11-04) : ajouter ou retirer une
// ligne de coût, et voir le prix conseillé se recalculer pendant qu'on tape.
// Le calcul est celui de `PriceEstimate` (app/models/price_estimate.rb), au
// centime près ; sans JavaScript, le serveur rend les mêmes chiffres.
const ROUNDING_CENTS = 500

export default class extends Controller {
  static targets = [
    "fixedRows", "variableRows", "fixedTemplate", "variableTemplate", "participants", "margin",
    "result", "incomplete", "incl", "excl", "fixedTotal", "variableTotal", "costPer",
    "breakEven", "breakEvenHint", "practiced", "practicedBox", "practicedIncl", "practicedExcl", "totalCostLabel", "totalCost", "netLabel", "net", "actualMargin", "commonPot"
  ]
  static values = {
    vat: Number, rate: Number,
    breakEvenZero: String, breakEvenOne: String, breakEvenOther: String, breakEvenNever: String,
    netLabel: String, totalCostLabel: String, breakEvenHint: String, breakEvenHintPracticed: String
  }

  connect() { this.recompute() }

  add(event) {
    const group = event.params.group
    const template = group === "fixed" ? this.fixedTemplateTarget : this.variableTemplateTarget
    const rows = group === "fixed" ? this.fixedRowsTarget : this.variableRowsTarget
    rows.insertAdjacentHTML("beforeend", template.innerHTML.replaceAll("INDEX", Date.now().toString()))
    rows.lastElementChild?.querySelector("input[type=text]")?.focus()
    this.recompute()
  }

  remove(event) {
    event.target.closest("[data-price-calculator-row]").remove()
    this.recompute()
  }

  recompute() {
    const fixed = this.sumRows(this.fixedRowsTarget)
    const variable = this.sumRows(this.variableRowsTarget)
    const participants = Math.max(parseInt(this.participantsTarget.value, 10) || 0, 0)
    const margin = Math.min(Math.max(this.number(this.marginTarget.value), 0), 95)
    const factor = 1 + this.vatValue / 100

    this.fixedTotalTarget.textContent = this.eur(fixed)
    this.variableTotalTarget.textContent = this.eur(variable)

    const costPer = participants > 0 ? Math.round(fixed / participants) + variable : null
    this.costPerTarget.textContent = costPer === null ? "" : this.eur(costPer)
    this.netLabelTarget.textContent = this.netLabelValue.replace("%{count}", participants)
    this.totalCostLabelTarget.textContent = this.totalCostLabelValue.replace("%{count}", participants)
    this.totalCostTarget.textContent = participants > 0 ? this.eur(fixed + variable * participants) : ""

    if (!costPer || costPer <= 0) {
      this.resultTarget.classList.add("hidden")
      this.incompleteTarget.classList.remove("hidden")
      for (const t of ["breakEven", "breakEvenHint", "net", "actualMargin", "commonPot"]) {
        if (this[`has${t[0].toUpperCase()}${t.slice(1)}Target`]) this[`${t}Target`].textContent = ""
      }
      return
    }

    const exact = Math.round(costPer / (1 - margin / 100))
    let incl = Math.round((exact * factor) / ROUNDING_CENTS) * ROUNDING_CENTS
    if (incl <= 0) incl = ROUNDING_CENTS
    const excl = Math.round(incl / factor)
    // Le prix pratiqué (2026-11-11) : s'il est indiqué, le seuil, le bénéfice et
    // la marge réelle se calculent dessus ; le prix conseillé reste affiché.
    const practicedIncl = Math.round(this.number(this.practicedTarget.value) * 100)
    const practiced = practicedIncl > 0
    const selectedExcl = practiced ? Math.round(practicedIncl / factor) : excl
    this.practicedTarget.placeholder = String(incl / 100)
    this.practicedBoxTarget.classList.toggle("hidden", !practiced)
    this.practicedInclTarget.textContent = practiced ? this.eur(practicedIncl) : ""
    this.practicedExclTarget.textContent = practiced ? this.eur(selectedExcl) : ""
    const unit = selectedExcl - variable
    const net = participants * unit - fixed

    this.resultTarget.classList.remove("hidden")
    this.incompleteTarget.classList.add("hidden")
    this.inclTarget.textContent = this.eur(incl)
    this.exclTarget.textContent = this.eur(excl)

    let breakEven = this.breakEvenNeverValue
    if (unit > 0) {
      const n = fixed === 0 ? 0 : Math.ceil(fixed / unit)
      breakEven = n === 0 ? this.breakEvenZeroValue : (n === 1 ? this.breakEvenOneValue : this.breakEvenOtherValue).replace("%{count}", n)
    }
    this.breakEvenTarget.textContent = breakEven
    this.breakEvenHintTarget.textContent = (practiced ? this.breakEvenHintPracticedValue : this.breakEvenHintValue).replace("%{price}", this.eur(selectedExcl))

    this.netTarget.textContent = this.eur(net)
    this.netTarget.classList.toggle("text-danger-600", net < 0)
    this.netTarget.classList.toggle("text-feuille-700", net >= 0)
    const revenue = participants * selectedExcl
    this.actualMarginTarget.textContent = revenue > 0
      ? `${(Math.round((net * 1000) / revenue) / 10).toLocaleString("fr-BE", { minimumFractionDigits: 1, maximumFractionDigits: 1 })} %`
      : ""
    if (this.hasCommonPotTarget) {
      this.commonPotTarget.textContent = this.eur(net > 0 && this.rateValue > 0 ? Math.round((net * this.rateValue) / 100) : 0)
    }
  }

  // Les totaux des lignes d'un groupe, posés sur chaque ligne au passage.
  sumRows(container) {
    let sum = 0
    for (const row of container.querySelectorAll("[data-price-calculator-row]")) {
      const quantity = Math.max(this.number(row.querySelector("[data-price-calculator-quantity]").value), 0)
      const unit = Math.max(Math.round(this.number(row.querySelector("[data-price-calculator-unit]").value) * 100), 0)
      const total = Math.round(quantity * unit)
      row.querySelector("[data-price-calculator-total]").textContent = this.eur(total)
      sum += total
    }
    return sum
  }

  number(value) { return parseFloat(String(value || "").replace(",", ".")) || 0 }

  eur(cents) {
    return (cents / 100).toLocaleString("fr-BE", { style: "currency", currency: "EUR" })
  }
}
