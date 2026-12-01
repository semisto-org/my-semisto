import { Controller } from "@hotwired/stimulus"

// T8 Réunions (ISC-831) — accepter ou écarter une action oubliée suggérée par
// Nova. Posé sur la section « Compte rendu » (rendue par utilisateur) ; les
// boutons vivent, eux, dans le HTML DIFFUSÉ — un `button_to` y embarquerait un
// jeton CSRF forgé hors session, donc on POSTe ici avec le jeton de LA page,
// lu au moment du clic (patron `meeting-actions` de T5).
//
// La réponse est un 204 : la liste des suggestions et le relevé d'actions
// reviennent tous les deux par diffusion Turbo, chez tout le monde, l'acteur
// compris. Rien à recomposer côté client.
export default class extends Controller {
  static values = { baseUrl: String }

  accept(event) {
    this.#send(event.params.id, "POST", "/accept")
  }

  dismiss(event) {
    this.#send(event.params.id, "DELETE", "")
  }

  #send(id, method, suffix) {
    if (!this.baseUrlValue || !id) return
    fetch(`${this.baseUrlValue}/${id}${suffix}`, {
      method,
      headers: {
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content,
        Accept: "application/json"
      },
      credentials: "same-origin"
    })
  }
}
