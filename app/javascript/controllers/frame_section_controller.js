import { Controller } from "@hotwired/stimulus"

// Redesign 2026-10-24 — une section du tiroir du téléphone se replie et
// retient son état (par section, dans ce navigateur). Gestion et Outils sont
// repliées par défaut sous 640 px : le tiroir tient sans défiler.
// Le stockage peut être refusé (navigation privée) : on retombe alors sur le
// défaut, sans erreur.
export default class extends Controller {
  static values = { key: String, collapsed: Boolean }

  connect() {
    const remembered = this.read()
    if (remembered !== null) this.element.open = remembered === "ouvert"
    else if (this.collapsedValue && window.matchMedia("(max-width: 639px)").matches) this.element.open = false
  }

  remember() {
    try { localStorage.setItem(this.key, this.element.open ? "ouvert" : "replie") } catch (_) {}
  }

  read() {
    try { return localStorage.getItem(this.key) } catch (_) { return null }
  }

  get key() { return `cadre.section.${this.keyValue}` }
}
