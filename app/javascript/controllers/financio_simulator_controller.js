import { Controller } from "@hotwired/stimulus"

// ISC-1543 (Phase 16) — « Et si… ? » : une dépense ponctuelle et une recette
// supplémentaire, posées le premier mois projeté, déplacent la projection et la
// marge avant le seuil de sécurité. Tout se passe ici, dans le navigateur :
// RIEN n'est enregistré, c'est un brouillon pour réfléchir ensemble.
//
// Le point de départ vient du serveur (la projection de `Financio::Treasury`,
// en centimes) ; un montant ajouté le premier mois se reporte sur tous les
// suivants, puisque chaque mois part du solde du précédent.
export default class extends Controller {
  static targets = ["spend", "extra", "spendLabel", "extraLabel", "bar", "barLabel", "margin", "marginText", "marginBox"]
  static values = { ends: Array, threshold: Number, months: Array, labels: Object }

  connect() {
    this.update()
  }

  update() {
    const spend = Number(this.spendTarget.value) * 100
    const extra = Number(this.extraTarget.value) * 100
    const ends = this.endsValue.map((cents) => cents - spend + extra)
    const low = Math.min(...ends)
    const lowIndex = ends.indexOf(low)
    const margin = low - this.thresholdValue
    const scale = Math.max(...ends, this.thresholdValue, 1) * 1.1

    this.spendLabelTarget.textContent = this.#eur(spend)
    this.extraLabelTarget.textContent = this.#eur(extra)

    this.barTargets.forEach((bar, i) => {
      bar.style.height = `${Math.max(Math.round(Math.max(ends[i], 0) / scale * 220), 2)}px`
      bar.classList.toggle("bg-danger-100", ends[i] < this.thresholdValue)
      bar.classList.toggle("bg-brand-300", ends[i] >= this.thresholdValue)
    })
    this.barLabelTargets.forEach((label, i) => { label.textContent = this.#eur(ends[i]) })

    const ok = margin >= 0
    this.marginTarget.textContent = `${ok ? "+" : "−"}${this.#eur(Math.abs(margin))}`
    this.marginBoxTarget.dataset.state = ok ? "ok" : "below"
    const month = this.monthsValue[lowIndex]
    this.marginTextTarget.textContent = ok
      ? this.labelsValue.ok.replace("%{month}", month).replace("%{amount}", this.#eur(margin))
      : this.labelsValue.below.replace("%{month}", month).replace("%{amount}", this.#eur(-margin))
  }

  #eur(cents) {
    const euros = Math.round(cents / 100)
    return `${euros.toLocaleString("fr-BE").replace(/ | /g, " ")} €`
  }
}
