import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// ISC-1574→1588 — la section « Propositions » de la fiche d'une réunion. Posé
// sur le wrapper RENDU PAR UTILISATEUR ; les lignes, elles, arrivent aussi par
// DIFFUSION Turbo (HTML user-agnostique). Deux choses que ce HTML ne sait pas
// faire seul, et qu'on fait ici :
//
//  1. « Retirer » se révèle à l'AUTEUR seul. La ligne porte `data-author-id`,
//     le wrapper le lecteur ; chaque ligne qui entre dans le DOM — au rendu de
//     la page comme à chaque diffusion — est comparée (`rowTargetConnected`).
//     La vraie garde est au modèle : ceci ne fait que ne pas montrer un geste
//     qui finirait en 403.
//  2. « Ajouter à l'ordre du jour » POSTe avec le jeton CSRF de LA page (un
//     `button_to` diffusé embarquerait un jeton forgé hors session). La réponse
//     est un Turbo Stream appliqué tout de suite chez l'acteur — les autres
//     reçoivent la même chose par la diffusion du modèle.
export default class extends Controller {
  static targets = ["row"]
  static values = { viewer: Number }

  rowTargetConnected(row) {
    row.classList.toggle("is-mine", this.hasViewerValue && Number(row.dataset.authorId) === this.viewerValue)
  }

  accept(event) {
    const button = event.currentTarget
    const url = event.params.url
    if (!url || button.disabled) return
    button.disabled = true
    fetch(url, {
      method: "POST",
      headers: {
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content,
        Accept: "text/vnd.turbo-stream.html"
      },
      credentials: "same-origin"
    })
      .then(r => (r.ok ? r.text() : Promise.reject(r)))
      .then(html => Turbo.renderStreamMessage(html))
      .catch(() => { button.disabled = false }) // un refus laisse la ligne en place
  }
}
