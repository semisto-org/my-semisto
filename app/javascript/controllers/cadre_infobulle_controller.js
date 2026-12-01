import { Controller } from "@hotwired/stimulus"

// 2026-10-27 — barre repliée, chaque icône dit son nom au survol (et au focus
// clavier). La bulle est `fixed` : la navigation défile dans sa propre zone,
// qui rognerait une bulle `absolute` posée hors de ses bords. Depuis le
// 2026-10-28, la barre n'est plus jamais dépliée : la bulle est le seul nom
// visible de chaque icône.
export default class extends Controller {
  static targets = ["bulle"]

  montrer(event) {
    const cible = event.target.closest("[data-cadre-libelle]")
    if (!cible || !this.element.contains(cible)) return this.cacher()
    const bord = cible.getBoundingClientRect()
    this.bulleTarget.textContent = cible.dataset.cadreLibelle
    this.bulleTarget.style.top = `${bord.top + bord.height / 2}px`
    this.bulleTarget.style.left = `${this.element.getBoundingClientRect().right + 8}px`
    this.bulleTarget.hidden = false
  }

  cacher(event) {
    if (event?.relatedTarget && event.target.closest("[data-cadre-libelle]")?.contains(event.relatedTarget)) return
    this.bulleTarget.hidden = true
  }
}
