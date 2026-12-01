import { Controller } from "@hotwired/stimulus"
import { placeDot } from "hill_curve"

// Hill Chart update composer drag (ISC-139/140). Dots are dragged horizontally
// along the hill; each drag updates the dot + label position and the hidden
// position input (0..100) that the server persists into a snapshot. Points
// never move on their own — manual only.
//
// #1035 — les points sont désormais des éléments HTML posés en POURCENTAGE sur
// un SVG étiré (`preserveAspectRatio="none"`, cf. `hill_charts/_hill`), et non
// des `<circle>` dans le repère du viewBox : un disque étiré serait une ellipse.
// La géométrie du glisser ne change pas — on lit toujours une fraction de la
// largeur du cadre.
export default class extends Controller {
  static targets = ["svg", "dot", "label", "input"]

  connect() {
    this.onMove = this.move.bind(this)
    this.onUp = this.end.bind(this)
  }

  start(event) {
    const dot = event.target.closest('[data-hill-chart-target="dot"]')
    if (!dot) return
    event.preventDefault()
    this.dragging = dot
    window.addEventListener("pointermove", this.onMove)
    window.addEventListener("pointerup", this.onUp)
  }

  move(event) {
    if (!this.dragging) return
    const rect = this.svgTarget.getBoundingClientRect()
    const raw = ((event.clientX - rect.left) / rect.width) * 100
    const id = this.dragging.dataset.listId
    const p = placeDot(this.dragging, this.labelFor(id), raw)
    const input = this.inputFor(id)
    if (input) input.value = p
  }

  end() {
    this.dragging = null
    window.removeEventListener("pointermove", this.onMove)
    window.removeEventListener("pointerup", this.onUp)
  }

  labelFor(id) { return this.labelTargets.find((l) => l.dataset.listId === id) }
  inputFor(id) { return this.inputTargets.find((i) => i.dataset.listId === id) }

  // Bind pointerdown via the controller element so dots added later still work.
  svgTargetConnected(svg) { svg.addEventListener("pointerdown", this.start.bind(this)) }
}
