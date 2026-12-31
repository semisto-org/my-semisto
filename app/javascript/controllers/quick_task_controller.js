import { Controller } from "@hotwired/stimulus"

// « Mes tâches » — la création rapide (2026-10-27). Trois destinations, un
// panneau par destination : on ne montre que celui de la pastille choisie, et
// l'échéance disparaît pour une réunion (un point d'ordre du jour a déjà la
// date de sa réunion).
//
// Sans JavaScript, rien n'est masqué : les trois panneaux restent visibles et
// le serveur ne lit que celui de la destination cochée.
export default class extends Controller {
  static targets = ["destination", "panel", "due"]

  connect() {
    this.sync()
  }

  sync() {
    const chosen = this.destinationTargets.find((radio) => radio.checked)?.value || "project"
    for (const panel of this.panelTargets) {
      const isActive = panel.dataset.destination === chosen
      panel.hidden = !isActive
      // Un champ masqué ne doit ni bloquer la soumission ni partir avec elle.
      panel.querySelectorAll("select, input").forEach((field) => { field.disabled = !isActive })
    }
    if (this.hasDueTarget) {
      this.dueTarget.hidden = chosen === "meeting"
      this.dueTarget.querySelectorAll("input").forEach((field) => { field.disabled = chosen === "meeting" })
    }
  }
}
