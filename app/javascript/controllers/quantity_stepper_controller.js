import { Controller } from "@hotwired/stimulus"

// 7b.4-V1 T3 (ISC-497) — stepper de quantité maître (D5) : − / + ajustent la
// saisie et soumettent ; le champ soumet aussi à l'édition directe. Jamais
// négatif — zéro plant est un brouillon valable, pas moins.
export default class extends Controller {
  static targets = ["input"]

  step(event) {
    const delta = Number(event.params.delta || 0)
    const value = Math.max(0, (Number(this.inputTarget.value) || 0) + delta)
    this.inputTarget.value = value
    this.submit()
  }

  submit() {
    this.inputTarget.form.requestSubmit()
  }
}
