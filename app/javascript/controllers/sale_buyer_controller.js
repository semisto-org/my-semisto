import { Controller } from "@hotwired/stimulus"

// Comptoir — l'acheteur d'une vente : « vente comptoir » ou contact. Montre le
// bloc du choix coché ; le serveur efface l'autre champ (`buyer`).
export default class extends Controller {
  static targets = ["choice", "panel"]

  connect() {
    this.sync()
  }

  sync() {
    const mode = this.choiceTargets.find((input) => input.checked)?.value
    this.panelTargets.forEach((panel) => {
      panel.hidden = panel.dataset.mode !== mode
    })
  }
}
