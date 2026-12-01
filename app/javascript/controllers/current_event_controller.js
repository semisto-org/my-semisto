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
    const maintenant = Date.now()
    let choisie = null

    for (const lien of this.eventTargets) {
      if (choisie) continue
      const ouverture = Date.parse(lien.dataset.opensAt)
      const fermeture = Date.parse(lien.dataset.closesAt)
      if (Number.isNaN(ouverture) || Number.isNaN(fermeture)) continue
      if (maintenant >= ouverture && maintenant < fermeture) choisie = lien
    }

    this.eventTargets.forEach((lien) => { lien.hidden = lien !== choisie })
    if (choisie) this.etat(choisie, maintenant)
  }

  // 2026-11-27 (Michael) — « Bientôt » tant que l'heure prévue n'est pas
  // arrivée, « En cours » ensuite. Le CSS lit `data-state` ; le nom accessible
  // suit, avec les deux libellés traduits rendus par le serveur.
  etat(lien, maintenant) {
    const debut = Date.parse(lien.dataset.startsAt)
    if (Number.isNaN(debut)) return
    const etat = maintenant < debut ? "soon" : "live"
    if (lien.dataset.state === etat) return
    lien.dataset.state = etat
    const nom = etat === "soon" ? lien.dataset.ariaSoon : lien.dataset.ariaLive
    if (nom) lien.setAttribute("aria-label", nom)
  }
}
