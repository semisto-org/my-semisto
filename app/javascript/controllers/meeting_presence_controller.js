import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"

// T3 Réunions (ISC-819) — le battement de présence. Posé sur la section
// Participants : s'abonne au canal dédié, bat toutes les ~15 s, se tait à la
// déconnexion. Il n'affiche RIEN lui-même : les ronds verts arrivent par la
// diffusion Turbo de la section (rendu serveur, user-agnostique) — dégradation
// propre : sans WebSocket, la page reste juste sans ronds, rien ne casse.
export default class extends Controller {
  static values = { recordingId: Number, interval: { type: Number, default: 15000 } }

  connect() {
    this.consumer = createConsumer()
    this.subscription = this.consumer.subscriptions.create(
      { channel: "MeetingPresenceChannel", recording_id: this.recordingIdValue },
      { connected: () => this.#startBeating() }
    )
  }

  disconnect() {
    clearInterval(this.timer)
    this.subscription?.unsubscribe()
    this.consumer?.disconnect()
  }

  #startBeating() {
    clearInterval(this.timer)
    this.timer = setInterval(() => this.subscription.perform("beat"), this.intervalValue)
  }
}
