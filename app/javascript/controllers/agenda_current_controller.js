import { Controller } from "@hotwired/stimulus"

// T3 Réunions (ISC-828/D9) — l'avancement MANUEL du point courant. Posé sur la
// section ODJ (rendu par utilisateur) ; les boutons « Passer à ce point » /
// « Terminer ce point » vivent, eux, dans le HTML DIFFUSÉ — un `button_to` y
// embarquerait un jeton CSRF forgé hors session (rendu broadcast), donc on
// POSTe ici, avec le jeton de la page, lu au moment du clic. La réponse est un
// 204 : le nouvel état revient par la diffusion Turbo, chez tout le monde,
// l'acteur compris. La vraie garde est au modèle (organisateurs, réunion en
// cours) — ce contrôleur ne fait que transporter le geste.
export default class extends Controller {
  static values = { moveUrl: String, finishUrl: String }

  move(event) {
    this.#post(this.moveUrlValue, "PATCH", { agenda_item_id: Number(event.params.item) })
  }

  finish() {
    this.#post(this.finishUrlValue, "POST", {})
  }

  // ISC-1062 (#1168) — marquer un point « traité », ou le rouvrir. L'URL vient
  // du bouton (elle porte l'id du point) et l'état EXPLICITE décide du verbe :
  // POST pose, DELETE retire — jamais un toggle aveugle, qui inverserait l'état
  // que l'écran croyait avoir alors qu'un autre organisateur vient de le changer.
  // Même mécanique que les deux gestes ci-dessus : 204, et tout revient par la
  // diffusion Turbo, chez tout le monde.
  cover(event) {
    const { url, covered } = event.params
    this.#post(url, covered ? "DELETE" : "POST", {})
  }

  #post(url, method, body) {
    if (!url) return
    fetch(url, {
      method,
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content,
        Accept: "application/json"
      },
      body: JSON.stringify(body),
      credentials: "same-origin"
    })
  }
}
