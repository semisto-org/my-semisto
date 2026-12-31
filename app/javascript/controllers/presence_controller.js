import { Controller } from "@hotwired/stimulus"

// « En ligne » (Michael, 2026-10-14) — le battement de cœur d'un onglet ouvert.
//
// Posé une fois dans le layout : tant que la page est VISIBLE, il poste au
// serveur au plus une fois par minute (`intervalle`). La réponse dit lesquelles
// des personnes affichées sont en ligne, et la pastille verte de chacune
// (`[data-presence-user-id]`, pastille « en ligne » d'une page v1) s'allume ou s'éteint
// sans recharger la page.
//
// Le dernier battement vit au niveau du MODULE, pas du contrôleur : une visite
// Turbo remplace le <body> et reconnecte le contrôleur ; repartir de zéro à
// chaque page ferait qu'une personne qui navigue vite ne battrait jamais.
let lastBeat = 0

export default class extends Controller {
  static values = { url: String, interval: { type: Number, default: 60000 } }

  connect() {
    this.onVisible = () => this.tick()
    document.addEventListener("visibilitychange", this.onVisible)
    this.timer = setInterval(() => this.tick(), 15000)
  }

  disconnect() {
    clearInterval(this.timer)
    document.removeEventListener("visibilitychange", this.onVisible)
  }

  tick() {
    if (document.visibilityState !== "visible") return
    if (Date.now() - lastBeat < this.intervalValue) return
    lastBeat = Date.now()
    this.beat()
  }

  async beat() {
    const badges = Array.from(document.querySelectorAll("[data-presence-user-id]"))
    const ids = [...new Set(badges.map((p) => p.dataset.presenceUserId))]
    try {
      const response = await fetch(this.urlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Accept: "application/json",
          "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
        },
        body: JSON.stringify({ ids })
      })
      if (!response.ok) return
      const { en_ligne: online } = await response.json()
      const lit = new Set(online.map(String))
      badges.forEach((p) => { p.hidden = !lit.has(p.dataset.presenceUserId) })
    } catch {
      // Réseau coupé : on garde l'affichage, le prochain battement corrigera.
    }
  }
}
