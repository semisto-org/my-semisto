import { Controller } from "@hotwired/stimulus"

// #1326 (ISC-1386) — le panneau « Carte publique », côté navigateur.
//
// Deux gestes, et rien d'autre : copier l'adresse, et reprendre la vue actuelle
// de l'éditeur comme vue par défaut de la carte.
//
// La vue se LIT sur le DOM — le groupe `world` du canvas porte déjà sa caméra
// en attribut (`translate(x y) scale(s)`). Aucune dépendance au contrôleur de
// l'éditeur : le panneau ne sait rien de lui, il lit ce qui est écrit à
// l'écran, et c'est exactement la même chaîne que la carte publique appliquera.
export default class extends Controller {
  static targets = [ "cameraX", "cameraY", "cameraS", "cameraLabel" ]

  useCurrentView() {
    const world = document.querySelector('[data-concept-canvas-target="world"]')
    const transform = world && world.getAttribute("transform")
    const match = transform && transform.match(/translate\(\s*(-?[\d.]+)[\s,]+(-?[\d.]+)\s*\)\s*scale\(\s*([\d.]+)\s*\)/)
    if (!match) return

    this.cameraXTarget.value = match[1]
    this.cameraYTarget.value = match[2]
    this.cameraSTarget.value = match[3]
    if (this.hasCameraLabelTarget) {
      this.cameraLabelTarget.textContent = this.cameraLabelTarget.dataset.confirmation || ""
    }
  }

  async copy(event) {
    const url = event.currentTarget.dataset.url
    if (!url || !navigator.clipboard) return

    try {
      await navigator.clipboard.writeText(url)
      const button = event.currentTarget
      const done = button.dataset.copiedLabel
      if (done) {
        const previous = button.textContent
        button.textContent = done
        setTimeout(() => { button.textContent = previous }, 1500)
      }
    } catch (_error) {
      // Le presse-papier peut être refusé (hors HTTPS, permission) : l'adresse
      // reste sélectionnable à la main juste à côté. On ne casse rien pour ça.
    }
  }
}
