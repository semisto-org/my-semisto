import { Controller } from "@hotwired/stimulus"

// Contacto (#264) — barre d'outils du tableau des contacts : recherche debouncée,
// filtres en auto-submit (GET → Turbo Frame), et « Réinitialiser ». Le contrôleur est
// posé sur le <form> : `this.element` EST le formulaire, et la barre reste STABLE (hors
// de la Turbo Frame des résultats) — donc le lien « Réinitialiser » n'est jamais un
// élément fraîchement échangé, ce qui rend son clic fiable (course de swap évitée).
// Progressive enhancement : sans JS, Entrée soumet la recherche et « Réinitialiser »
// reste un vrai lien vers la liste non filtrée (data-turbo-frame _top).
export default class extends Controller {
  static targets = ["clear"]

  connect() {
    this.syncClear()
  }

  // Changement d'un select de filtre → soumission immédiate.
  submit() {
    this.syncClear()
    this.element.requestSubmit()
  }

  // Frappe dans la recherche → soumission différée (300 ms) : focus conservé, URL qui
  // avance, recherche instantanée sans marteler le serveur.
  debouncedSubmit() {
    this.syncClear()
    clearTimeout(this._debounce)
    this._debounce = setTimeout(() => this.element.requestSubmit(), 300)
  }

  // Affiche « Réinitialiser » dès qu'un champ porte une valeur (recherche OU filtre).
  // Piloté ici (et non par le rendu serveur) car la barre ne se re-rend pas lors d'une
  // mise à jour frame-only : l'état du lien suit donc toujours les champs réels.
  syncClear() {
    if (!this.hasClearTarget) return
    const dirty = Array.from(this.element.querySelectorAll("input[type=search], input[type=text], select"))
      .some((el) => el.value)
    this.clearTarget.hidden = !dirty
  }
}
