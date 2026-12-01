import { Controller } from "@hotwired/stimulus"

// Le bouton « A » du composer de chat — leur bascule de mise en forme.
//
// Chez eux comme chez nous, la barre est REPLIÉE au repos : leur `lexxy-toolbar`
// est en `display: none` et ce bouton la révèle. Un composer de chat s'ouvre sur
// un champ, pas sur une barre d'outils.
//
// #597 — ce contrôleur ne fait plus QUE ça. Il portait avant `wrap` et `quote`,
// qui entouraient la sélection de marques markdown (`**gras**`, `> citation`)
// parce que le corps était une chaîne simple. Les boutons de la barre parlent
// maintenant à Lexxy par `data-command`, et c'est Lexxy qui édite le document :
// il n'y a plus de syntaxe à connaître, donc plus de marques à poser.
export default class extends Controller {
  static targets = ["bar", "field"]

  toggle(event) {
    event.preventDefault()
    this.barTarget.hidden = !this.barTarget.hidden
    event.currentTarget.setAttribute("aria-expanded", String(!this.barTarget.hidden))
    if (!this.barTarget.hidden) this.fieldTarget.focus()
  }
}
