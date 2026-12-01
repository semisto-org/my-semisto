import { Controller } from "@hotwired/stimulus"

// Aperçu en direct de la TVA et du TTC d'une dépense/recette pendant la saisie.
// Reproduit le calcul serveur (VatSplit), en cents :
//   • montant saisi HT   : TVA = HT × taux, arrondie au cent ;
//   • saisi TVA COMPRISE : HT = TTC / (1 + taux) arrondi, TVA = TTC − HT — le TTC
//     saisi reste exact au cent (arrondi TVA, 2026-10-20).
// Exonéré / intracom / 0 % / TVA non déductible = pas de TVA à décompter.
// MULTI-TAUX : dès qu'une ligne de ventilation (data-vat-line) porte un montant,
// les lignes font foi — HT/TVA/TTC = sommes des lignes, champs principaux estompés
// (le serveur les ignore, l'aperçu doit dire la même chose que lui).
export default class extends Controller {
  static targets = ["ht", "rate", "vat", "ttc", "htOut", "mode", "mono", "multiBadge"]
  static values = { zeroRates: { type: Array, default: ["0", "exempt", "intracom", "non_deductible"] } }

  connect() {
    this.included = this.vatIncluded()
    this.compute()
  }

  compute() {
    const included = this.vatIncluded()
    const lines = this.liveLines()
    let ht = 0, vat = 0
    if (lines.length > 0) {
      for (const line of lines) {
        const split = this.split(this.cents(line.amount.value), line.rate.value, included)
        ht += split.ht
        vat += split.vat
      }
    } else {
      ({ ht, vat } = this.split(this.cents(this.htTarget.value), this.rateTarget.value, included))
    }
    if (this.hasHtOutTarget) this.htOutTarget.textContent = this.format(ht)
    if (this.hasVatTarget) this.vatTarget.textContent = this.format(vat)
    if (this.hasTtcTarget) this.ttcTarget.textContent = this.format(ht + vat)
    this.toggleMono(lines.length > 0)
  }

  // Bascule HT ↔ TVAC : les montants déjà saisis sont convertis, pour que le
  // total ne change pas sous les yeux — seule la façon de le saisir change (au
  // cent d'arrondi près en revenant au HT : c'est justement l'écart corrigé).
  switchMode() {
    const included = this.vatIncluded()
    if (included === this.included) return
    const convert = (input, rate) => {
      if (!input || input.value.trim() === "") return
      const split = this.split(this.cents(input.value), rate, this.included)
      input.value = this.plain(included ? split.ht + split.vat : split.ht)
    }
    convert(this.htTarget, this.rateTarget.value)
    for (const line of this.liveLines()) convert(line.amount, line.rate.value)
    this.included = included
    this.compute()
  }

  // { ht, vat } en cents, depuis un montant saisi HT ou TTC.
  split(cents, rateValue, included) {
    const r = this.zeroRatesValue.includes(rateValue) ? 0 : (parseFloat(rateValue) || 0) // taux décimaux possibles (ISC-222)
    if (included) {
      const ht = r === 0 ? cents : Math.round(cents / (1 + r / 100))
      return { ht, vat: cents - ht }
    }
    return { ht: cents, vat: Math.round(cents * r / 100) }
  }

  vatIncluded() {
    const checked = this.modeTargets.find((input) => input.checked)
    return checked ? checked.value === "true" : false
  }

  // Lignes de ventilation vivantes (non marquées _destroy) avec un montant saisi.
  liveLines() {
    return [...this.element.querySelectorAll("[data-vat-line]")].flatMap((row) => {
      const destroy = row.querySelector("input[name*='_destroy']")
      if (destroy && destroy.value === "1") return []
      const amount = row.querySelector("[data-vat-line-amount]")
      const rate = row.querySelector("[data-vat-line-rate]")
      if (!amount || !rate || this.parse(amount.value) === 0) return []
      return [{ amount, rate }]
    })
  }

  // En multi-taux : estompe HT/taux principaux et affiche le badge « les lignes font foi ».
  toggleMono(multi) {
    for (const el of [this.htTarget, this.rateTarget]) {
      el.classList.toggle("opacity-40", multi)
      el.classList.toggle("pointer-events-none", multi)
    }
    if (this.hasMultiBadgeTarget) this.multiBadgeTarget.hidden = !multi
  }

  parse(value) {
    const n = parseFloat((value || "").toString().replace(/\s/g, "").replace(",", "."))
    return isNaN(n) ? 0 : n
  }

  cents(value) { return Math.round(this.parse(value) * 100) }

  plain(cents) { return (cents / 100).toFixed(2).replace(".", ",") }

  format(cents) {
    return new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR" }).format(cents / 100)
  }
}
