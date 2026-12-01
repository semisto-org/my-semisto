import { Controller } from "@hotwired/stimulus"

// #1037 — QUI A ÉCRIT CETTE LIGNE, quand le serveur ne pouvait pas le dire.
//
// Un fil de ping se lit à deux voix : ses propres messages à droite sur blanc,
// ceux des autres à gauche sur gris (CSS `.tn-ping-line[data-mine]`). Le rendu
// en requête sait de quel côté aller — `Current.user` y est le lecteur.
//
// La DIFFUSION temps réel, elle, ne le sait pas : `PingMessage#diffuser_creation`
// rend le partiel HORS requête et envoie le MÊME HTML à tous les abonnés d'une
// conversation. Une ligne arrivée par ce chemin est donc rendue « pas de moi »,
// ce qui est juste pour celui qui la reçoit et faux pour l'onglet de celui qui
// l'a écrite. Ce contrôleur rétablit le côté à la connexion — Stimulus connecte
// les éléments insérés par un Turbo Stream, la correction est donc immédiate.
//
// Il ne fait QUE basculer un attribut : aucun style ici, tout le dessin vit
// dans la feuille.
export default class extends Controller {
  static values = { creatorId: Number }

  connect() {
    const moi = document.querySelector("meta[name='current-user-id']")?.content
    // Pas de lecteur identifié (page publique, capture hors session) : on ne
    // touche à rien plutôt que de retirer un `data-mine` posé par le serveur.
    if (!moi) return

    this.element.toggleAttribute("data-mine", String(this.creatorIdValue) === moi)
  }
}
