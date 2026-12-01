import { Controller } from "@hotwired/stimulus"

// P.2 — pas-à-pas de quantité d'une ligne de panier. Les boutons +/− ajustent le
// champ numérique (borné 1–200) et soumettent la ligne (PATCH) ; le champ soumet
// aussi à la saisie. Le cap au stock réel est fait côté serveur (CartItem).
export default class extends Controller {
  static targets = ["input"]

  step(event) {
    const delta = Number(event.currentTarget.dataset.delta || 0)
    this.set(Number(this.inputTarget.value || 1) + delta)
  }

  change() {
    this.set(Number(this.inputTarget.value || 1))
  }

  set(value) {
    const bounded = Math.max(1, Math.min(200, value || 1))
    this.inputTarget.value = bounded
    if (this.element.requestSubmit) this.element.requestSubmit()
    else this.element.submit()
  }
}
