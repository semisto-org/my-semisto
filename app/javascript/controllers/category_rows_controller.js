import { Controller } from "@hotwired/stimulus"

// Retirer une catégorie de la liste des défauts du hub, c'est vider son nom : la
// liste s'enregistre EN BLOC et une ligne sans nom n'en est pas une. Le bouton
// vide donc les deux champs de sa ligne plutôt que d'appeler un `destroy` qui
// n'existe pas — et l'enregistrement suivant la fait disparaître.
export default class extends Controller {
  clear(event) {
    const ligne = event.currentTarget.closest("div")
    ligne.querySelectorAll("input").forEach((champ) => { champ.value = "" })
    ligne.querySelector("input")?.focus()
  }
}
