import { Controller } from "@hotwired/stimulus"

// LA LIGNE D'AJOUT DES SOUS-TÂCHES (2026-08-28) — le focus qui revient.
//
// L'ajout se fait dans un cadre Turbo : à la réponse, tout le contenu du cadre
// est remplacé, et le focus retombe sur le <body>. Écrire cinq sous-tâches
// demandait donc cinq clics dans le champ entre deux frappes. Le contrôleur vit
// sur le CADRE (le seul élément qui survit au remplacement) : il retient qu'un
// ajout est parti, et remet le curseur dans le champ neuf quand il arrive.
//
// Pas d'`autofocus` sur le champ : il se déclencherait aussi à l'ouverture de la
// page, et voler le focus à qui vient lire une tâche est pire que le perdre.
export default class extends Controller {
  static targets = ["input"]

  armFocus() {
    this.pending = true
  }

  focusComposer() {
    if (!this.pending) return
    this.pending = false
    if (this.hasInputTarget) this.inputTarget.focus()
  }
}
