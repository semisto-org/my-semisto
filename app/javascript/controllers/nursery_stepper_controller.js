import { Controller } from "@hotwired/stimulus"

// P.2 — stepper de quantité posé DIRECTEMENT sur le catalogue et la fiche plante :
// commander en masse SANS quitter la liste. −/+ ajustent la quantité d'un lot au
// panier (0 = retirer), la saisie clavier fixe une valeur. Chaque changement soumet
// le form (PATCH → Turbo Stream : le stepper, la barre panier et les badges se
// mettent à jour, aucun rechargement). Le cap au stock réel reste côté serveur.
export default class extends Controller {
  static targets = ["input"]

  step(event) {
    event.preventDefault()
    const delta = Number(event.currentTarget.dataset.delta || 0)
    this.commit(Number(this.inputTarget.value || 0) + delta)
  }

  change() {
    this.commit(Number(this.inputTarget.value || 0))
  }

  commit(value) {
    const bounded = Math.max(0, Math.min(200, Math.round(value) || 0))
    this.inputTarget.value = bounded
    if (this.element.requestSubmit) this.element.requestSubmit()
    else this.element.submit()
  }
}
