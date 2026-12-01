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
    const choisie = this.destinationTargets.find((radio) => radio.checked)?.value || "project"
    for (const panel of this.panelTargets) {
      const actif = panel.dataset.destination === choisie
      panel.hidden = !actif
      // Un champ masqué ne doit ni bloquer la soumission ni partir avec elle.
      panel.querySelectorAll("select, input").forEach((champ) => { champ.disabled = !actif })
    }
    if (this.hasDueTarget) {
      this.dueTarget.hidden = choisie === "meeting"
      this.dueTarget.querySelectorAll("input").forEach((champ) => { champ.disabled = choisie === "meeting" })
    }
  }
}
