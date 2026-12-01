import { Controller } from "@hotwired/stimulus"

// La toile du workflow d'un type : l'étape ouverte dans le panneau reste en
// vue quand la page se recharge (après un enregistrement, « + Tâche »…). On
// fait défiler la toile seule, jamais la page.
export default class extends Controller {
  static targets = ["selected"]

  connect() {
    if (!this.hasSelectedTarget) return
    const node = this.selectedTarget
    this.element.scrollTop = Math.max(0, node.offsetTop - this.element.clientHeight / 3)
  }
}
