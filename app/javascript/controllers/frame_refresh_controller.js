import { Controller } from "@hotwired/stimulus"

// 2026-10-28 — relit un <turbo-frame src="…"> à intervalle régulier (la
// pastille « N en ligne » d'une visio). Rien quand l'onglet est caché : on ne
// demande pas à Google qui est là pour un écran que personne ne regarde.
export default class extends Controller {
  static values = { interval: { type: Number, default: 30000 } }

  connect() {
    this.timer = setInterval(() => {
      if (!document.hidden && this.element.src) this.element.reload()
    }, this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
  }
}
