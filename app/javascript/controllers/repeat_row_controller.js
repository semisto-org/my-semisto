import { Controller } from "@hotwired/stimulus"

// #601 — la rangée « Répéter » ne se montre qu'une fois une échéance choisie.
//
// C'est leur règle, mesurée le 2026-08-03 : chez eux la field-row « Repeat » est
// en `display: none` tant qu'aucune date n'est posée. Elle a du sens : une
// récurrence sans ancre ne sait pas de quoi elle repart.
//
// Le serveur rend la rangée déjà `hidden` quand la tâche n'a pas d'échéance —
// donc sans JavaScript on ne voit simplement jamais un champ qui ne servirait à
// rien, plutôt qu'un champ qui promet ce qu'il ne peut pas tenir. Le contrôleur
// n'ajoute que la RÉVÉLATION à la volée, quand on remplit la date.
export default class extends Controller {
  static targets = ["date", "row", "select"]

  connect() {
    this.sync()
  }

  sync() {
    if (!this.hasRowTarget || !this.hasDateTarget) return
    const anchored = this.dateTarget.value !== ""
    this.rowTarget.hidden = !anchored
    // Une date effacée annule la règle : la garde vit aussi au serveur
    // (`recurrence = "none"` sans `due_on`), mais laisser « Toutes les semaines »
    // sélectionné sous un champ vide serait mentir à l'œil.
    if (!anchored && this.hasSelectTarget) this.selectTarget.value = "none"
  }
}
