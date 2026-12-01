import { Controller } from "@hotwired/stimulus"

// T5 Réunions (ISC-813) — « réglé en séance », dé-cochable. Posé sur la
// section Actions (rendu par utilisateur) ; les boutons vivent, eux, dans le
// HTML DIFFUSÉ — un `button_to` y embarquerait un jeton CSRF forgé hors
// session (rendu broadcast), donc on POSTe ici, avec le jeton de la page, lu
// au moment du clic (patron `agenda-current` de T3). L'état VOULU voyage dans
// la méthode (POST coche, DELETE décoche) — jamais un toggle aveugle. La
// réponse est un 204 : le nouvel état revient par la diffusion Turbo, chez
// tout le monde, l'acteur compris.
export default class extends Controller {
  static values = { baseUrl: String }

  toggleDone(event) {
    const { id, done } = event.params
    if (!this.baseUrlValue || !id) return
    fetch(`${this.baseUrlValue}/${id}/done_inline`, {
      method: done ? "DELETE" : "POST",
      headers: {
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content,
        Accept: "application/json"
      },
      credentials: "same-origin"
    })
  }
}
