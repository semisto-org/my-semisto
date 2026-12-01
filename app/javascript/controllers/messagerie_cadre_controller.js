import { Controller } from "@hotwired/stimulus"

// La Messagerie occupe TOUT l'espace entre la barre du haut et la My Bar
// (Michael, 2026-10-05 : « full width, full height »). La My Bar est `fixed` :
// la page doit lui réserver exactement sa hauteur, sinon le composer passe
// dessous ou un liseré de fond reste visible. Cette hauteur varie avec sa
// densité (avatar, onglets, inset du téléphone) : on la MESURE, comme le fait
// `current_event_controller`, et on la pose sur la racine, où
// `.tn-plein-ecran` la lit. Le CSS garde une valeur de repli.
export default class extends Controller {
  connect() {
    this.barre = document.querySelector(".tn-my-bar")
    if (!this.barre) return
    this.mesurer()
    this.observateur = new ResizeObserver(() => this.mesurer())
    this.observateur.observe(this.barre)
  }

  disconnect() {
    this.observateur?.disconnect()
  }

  mesurer() {
    const hauteur = Math.round(this.barre.getBoundingClientRect().height)
    if (hauteur > 0) document.documentElement.style.setProperty("--tn-my-bar-h", `${hauteur}px`)
  }
}
