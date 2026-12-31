import { Controller } from "@hotwired/stimulus"

// 2026-10-30 (Michael) — une boîte qui DÉFILE et dont une Turbo Frame intérieure
// se recharge garde sa position de défilement.
//
// La popup « Mes tâches » recharge sa frame intérieure à chaque geste (cocher,
// ↑, déplacer, archiver). Le rendu retire puis repose tout le contenu : le
// navigateur perd son point d'ancrage et la boîte saute, parfois jusqu'en haut.
// On note la position juste avant le rendu, on la remet juste après.
//
// Un élément du nouveau contenu marqué `data-frame-scroll-reveal` est ensuite
// amené dans la vue, au plus court (`block: "nearest"`) : le formulaire
// « Déplacer » s'ouvre sous la ligne cliquée, et peut dépasser le bas.
//
// À poser sur l'élément qui défile (ici le <dialog>), pas sur la frame.
export default class extends Controller {
  connect() {
    this.before = (event) => {
      if (this.element.contains(event.target)) this.position = this.element.scrollTop
    }
    this.after = (event) => {
      if (!this.element.contains(event.target) || this.position === undefined) return
      this.element.scrollTop = this.position
      this.position = undefined
      requestAnimationFrame(() => {
        event.target.querySelector("[data-frame-scroll-reveal]")?.scrollIntoView({ block: "nearest" })
      })
    }
    this.element.addEventListener("turbo:before-frame-render", this.before)
    this.element.addEventListener("turbo:frame-render", this.after)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-frame-render", this.before)
    this.element.removeEventListener("turbo:frame-render", this.after)
  }
}
