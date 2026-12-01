import { Controller } from "@hotwired/stimulus"

// Fiche d'une dépense / recette en plein écran : passer d'une pièce jointe à
// l'autre sans recharger la modale. Toutes les pièces sont déjà rendues (les PDF
// en `loading="lazy"`, si bien qu'une pièce cachée ne se charge qu'à son tour) ;
// l'onglet actif porte `aria-selected`, d'où vient aussi son style.
export default class extends Controller {
  static targets = ["tab", "panel"]

  show(event) {
    const index = Number(event.currentTarget.dataset.index)
    this.tabTargets.forEach((tab, i) => tab.setAttribute("aria-selected", String(i === index)))
    this.panelTargets.forEach((panel, i) => { panel.hidden = i !== index })
  }
}
