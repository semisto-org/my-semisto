import { Controller } from "@hotwired/stimulus"

// 2026-11-04 — le bandeau « Mon herbier » de l'accueil se lit de gauche à
// droite, des plus anciens tampons aux cercles à cueillir. Sur un écran étroit,
// il s'ouvre sur sa fin : le dernier tampon et ce qui vient, pas le plus ancien.
// Le fondu passe alors à gauche, du côté de ce qui reste à faire défiler.
export default class extends Controller {
  connect() {
    this.update = this.update.bind(this)
    this.element.scrollLeft = this.element.scrollWidth
    this.element.addEventListener("scroll", this.update, { passive: true })
    this.update()
  }

  disconnect() {
    this.element.removeEventListener("scroll", this.update)
  }

  update() {
    const el = this.element
    const max = el.scrollWidth - el.clientWidth
    el.dataset.fadeStart = el.scrollLeft > 4 ? "true" : "false"
    el.dataset.fadeEnd = el.scrollLeft < max - 4 ? "true" : "false"
  }
}
