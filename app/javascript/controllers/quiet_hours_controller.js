import { Controller } from "@hotwired/stimulus"

// #137 — le détail des heures calmes (plages + jours travaillés) ne s'affiche que
// si le mode « Heures de travail seulement » est choisi ; « Toujours (24/7) » le masque.
export default class extends Controller {
  static targets = ["radio", "details"]

  connect() {
    this.refresh()
  }

  refresh() {
    const workHours = this.radioTargets.find((r) => r.checked)?.value === "true"
    this.detailsTarget.hidden = !workHours
  }
}
