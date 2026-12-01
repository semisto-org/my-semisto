import { Controller } from "@hotwired/stimulus"

// Rend une rangée de tableau entièrement cliquable (file Nurserio, etc.) sans
// casser les liens/boutons internes ni la sélection de texte au drag.
// Progressive enhancement : sans JS, le lien du n° dans la rangée fait le travail.
//
//   <tr data-controller="row-link" data-row-link-url-value="/chemin"
//       data-action="click->row-link#visit">
//
// `data-row-link-frame-value="document_modal"` ouvre l'adresse dans ce
// turbo-frame (la fiche en modale des listes d'Administratif) plutôt qu'en page.
export default class extends Controller {
  static values = { url: String, frame: String }

  visit(event) {
    if (event.target.closest("a, button, input, select, label")) return
    if (window.getSelection()?.toString()) return

    if (!window.Turbo) { window.location = this.urlValue; return }
    this.frameValue ? window.Turbo.visit(this.urlValue, { frame: this.frameValue }) : window.Turbo.visit(this.urlValue)
  }
}
