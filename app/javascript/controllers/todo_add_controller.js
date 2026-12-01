import { Controller } from "@hotwired/stimulus"

// ISC-612 — Échap replie le formulaire d'ajout de tâche (le <details> de
// `todosets/_todo_add`). C'est le geste de FIN de la saisie en rafale, comme
// chez eux : le formulaire s'efface, le déclencheur revient et reprend le
// focus. Le repli reste natif (<details>) : sans JavaScript, tout marche
// encore — ce contrôleur n'ajoute QUE la touche clavier.
export default class extends Controller {
  close(event) {
    if (!this.element.open) return
    // Le typeahead @mention ouvert consomme son propre Échap : tant que son
    // menu est visible, Échap ferme LE MENU, pas le formulaire.
    if (document.querySelector(".lexxy-prompt-menu--visible")) return
    event.preventDefault()
    this.element.open = false
    this.element.querySelector("summary")?.focus()
  }
}
