import { Controller } from "@hotwired/stimulus"

// ISC-1236/1237 (#1242) — LA CASE « HEURES HORS FORFAIT CLIENT » SUIT LE
// SEGMENT. Elle ne veut rien dire sur du Semos (il n'y a pas de forfait à
// dépasser sur du temps qui n'est pas vendu) : elle ne se montre que quand
// « Facturable » est retenu, et le retour au Semos la DÉCOCHE en plus de la
// masquer — une case cochée qu'on ne voit plus est un piège, et le serveur la
// refuserait (invariant `Timesheet#hors_forfait_suppose_facturable`).
//
// UN SEUL contrôleur pour les TROIS formulaires — tiroir de pointage, écran
// d'édition, pointage de groupe d'une réunion — parce que c'est la même règle.
// Dans le pointage de groupe il y a une instance PAR PERSONNE : le contrôleur
// ne cherche jamais dans le document, seulement dans son propre élément, si
// bien que la case de l'un ne suit pas le segment de l'autre.
//
// Sans JavaScript, la case reste VISIBLE et cochable : les trois contrôleurs ne
// la lisent que si « Facturable » est retenu, donc la saisie reste juste — elle
// est seulement moins guidée.
export default class extends Controller {
  static targets = ["radio", "beyond", "beyondCheckbox"]

  connect() {
    this.refresh()
  }

  refresh() {
    const facturable = this.radioTargets.some((radio) => radio.checked && radio.value === "1")

    // `hidden` plutôt qu'une classe : l'attribut retire l'élément de la mise en
    // page ET de l'arbre d'accessibilité, et un banc système peut le MESURER
    // (`visible?`) au lieu de relire le JS.
    this.beyondTarget.hidden = !facturable
    if (!facturable && this.hasBeyondCheckboxTarget) this.beyondCheckboxTarget.checked = false
  }
}
