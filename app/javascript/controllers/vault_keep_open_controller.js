import { Controller } from "@hotwired/stimulus"

// « Keep folders open » — leur bascule, relevée le 2026-08-02 sur Docs & Files.
//
// Deux choses, dont la seconde est celle qu'on oublie :
//   1. cochée, elle ouvre TOUS les dossiers de la liste ;
//   2. elle se DÉCOCHE d'elle-même dès qu'on referme un dossier à la main —
//      sinon la case dirait « tout est ouvert » devant un dossier fermé.
//
// Depuis #569, l'état vit sur `users` : une préférence de LECTURE, la même sur
// tous les appareils — le localStorage la perdait à chaque navigateur neuf.
// L'ouverture par dossier vit dans `folder_expansions` ; ouvrir chez soi
// n'ouvre rien chez les autres.
export default class extends Controller {
  static targets = ["checkbox"]
  static values = { url: String }

  toggle() {
    this.persist(this.checkboxTarget.checked)
    this.apply()
  }

  // Fermer un dossier à la main coupe la bascule — visuellement ici ; en base,
  // c'est le PATCH du dossier replié qui s'en charge (le serveur fige l'état
  // des autres avant d'éteindre : seul le dossier fermé se ferme).
  disable() {
    if (!this.checkboxTarget.checked) return
    this.checkboxTarget.checked = false
  }

  apply() {
    const ouvrir = this.checkboxTarget.checked
    if (!ouvrir) return
    this.element.querySelectorAll("details[data-controller~=folder-expand]").forEach((d) => { d.open = true })
  }

  persist(keepOpen) {
    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
      },
      body: JSON.stringify({ keep_open: keepOpen ? "1" : "0" })
    })
  }
}
