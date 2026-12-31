import { Controller } from "@hotwired/stimulus"

// 2026-10-27 — barre repliée, chaque icône dit son nom au survol (et au focus
// clavier). La bulle est `fixed` : la navigation défile dans sa propre zone,
// qui rognerait une bulle `absolute` posée hors de ses bords. Depuis le
// 2026-10-28, la barre n'est plus jamais dépliée : la bulle est le seul nom
// visible de chaque icône.
export default class extends Controller {
  static targets = ["bubble"]

  show(event) {
    const target = event.target.closest("[data-frame-label]")
    if (!target || !this.element.contains(target)) return this.hide()
    const edge = target.getBoundingClientRect()
    this.bubbleTarget.textContent = target.dataset.frameLabel
    this.bubbleTarget.style.top = `${edge.top + edge.height / 2}px`
    this.bubbleTarget.style.left = `${this.element.getBoundingClientRect().right + 8}px`
    this.bubbleTarget.hidden = false
  }

  hide(event) {
    if (event?.relatedTarget && event.target.closest("[data-frame-label]")?.contains(event.relatedTarget)) return
    this.bubbleTarget.hidden = true
  }
}
