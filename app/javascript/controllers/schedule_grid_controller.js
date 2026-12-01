import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Grille du calendrier de projet (art. 1120). Clic sur la zone vide d'une case
// « jour » → ouvre le composer prérempli à cette date dans la modale (Turbo
// Frame). Les événements sont des liens Turbo autonomes (data-turbo-frame) qui
// gèrent leur propre modale de détails : on ignore donc les clics qui tombent
// sur un élément marqué [data-calendar-item] pour ne pas déclencher la création.
//
// Chaque case porte un lien caché [data-calendar-new-link] (porteur d'URL,
// fallback sans JS) ; la navigation passe par Turbo.visit({ frame }) — un clic
// synthétique sur une ancre display:none s'est montré non déterministe
// (l'interception Turbo le manque par intermittence).
export default class extends Controller {
  newEvent(event) {
    if (event.target.closest("[data-calendar-item]")) return
    const link = event.currentTarget.querySelector("[data-calendar-new-link]")
    if (link) Turbo.visit(link.href, { frame: "schedule_modal" })
  }
}
