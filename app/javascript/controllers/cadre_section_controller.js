import { Controller } from "@hotwired/stimulus"

// Redesign 2026-10-24 — une section du tiroir du téléphone se replie et
// retient son état (par section, dans ce navigateur). Gestion et Outils sont
// repliées par défaut sous 640 px : le tiroir tient sans défiler.
// Le stockage peut être refusé (navigation privée) : on retombe alors sur le
// défaut, sans erreur.
export default class extends Controller {
  static values = { cle: String, replie: Boolean }

  connect() {
    const retenu = this.lire()
    if (retenu !== null) this.element.open = retenu === "ouvert"
    else if (this.replieValue && window.matchMedia("(max-width: 639px)").matches) this.element.open = false
  }

  retenir() {
    try { localStorage.setItem(this.cle, this.element.open ? "ouvert" : "replie") } catch (_) {}
  }

  lire() {
    try { return localStorage.getItem(this.cle) } catch (_) { return null }
  }

  get cle() { return `cadre.section.${this.cleValue}` }
}
