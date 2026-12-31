import { Controller } from "@hotwired/stimulus"

// ISC-1272 (#1256) — L'HORLOGE LOCALE DU BOUTON « ÉVÉNEMENT EN COURS ».
//
// Le serveur rend les fenêtres de la JOURNÉE (début/fin en ISO 8601) une fois,
// au chargement de la page ; ce contrôleur décide laquelle est visible et se
// réévalue à intervalle régulier. Aucune requête réseau n'est ajoutée : la My
// Bar est rendue sur chaque page de l'application, un sondage par utilisateur
// connecté et par minute serait une charge permanente pour un bouton.
//
// Même tic-tac que `countdown_controller.js` (ISC-57), sans la seconde : on ne
// compte pas à rebours ici, on ouvre et on ferme une fenêtre — dix secondes
// suffisent, et un `setInterval` d'une seconde sur toutes les pages de l'app
// n'aurait acheté que du réveil de processeur.
export default class extends Controller {
  static targets = ["event"]
  static values = { interval: { type: Number, default: 10000 } }

  connect() {
    this.tick()
    this.timer = setInterval(() => this.tick(), this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  // La PREMIÈRE fenêtre qui couvre l'instant gagne : le serveur les a rendues du
  // début le plus récent au plus ancien, si bien que deux événements qui se
  // chevauchent donnent un seul bouton, celui commencé le plus récemment
  // (ISC-1270).
  tick() {
    const now = Date.now()
    let chosen = null

    for (const link of this.eventTargets) {
      if (chosen) continue
      const opening = Date.parse(link.dataset.opensAt)
      const closing = Date.parse(link.dataset.closesAt)
      if (Number.isNaN(opening) || Number.isNaN(closing)) continue
      if (now >= opening && now < closing) chosen = link
    }

    this.eventTargets.forEach((link) => { link.hidden = link !== chosen })
    if (chosen) this.state(chosen, now)
  }

  // 2026-11-27 (Michael) — « Bientôt » tant que l'heure prévue n'est pas
  // arrivée, « En cours » ensuite. Le CSS lit `data-state` ; le nom accessible
  // suit, avec les deux libellés traduits rendus par le serveur.
  state(link, now) {
    const start = Date.parse(link.dataset.startsAt)
    if (Number.isNaN(start)) return
    const state = now < start ? "soon" : "live"
    if (link.dataset.state === state) return
    link.dataset.state = state
    const name = state === "soon" ? link.dataset.ariaSoon : link.dataset.ariaLive
    if (name) link.setAttribute("aria-label", name)
  }
}
