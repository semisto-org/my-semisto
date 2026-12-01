import { Controller } from "@hotwired/stimulus"

// Rapprochement en deux volets (2026-10-20) — la file à gauche, le mouvement
// choisi à droite (turbo-frame `reconcile_detail`). Le clavier de la maquette :
//   J / K   mouvement suivant / précédent
//   Entrée  rapprocher la meilleure proposition (seulement quand elle est nette)
//   E       écarter le mouvement
//   N       créer la pièce depuis le mouvement
// Jamais pendant une saisie, jamais avec un modificateur : ⇧J, ⌘J et les autres
// raccourcis globaux (keyboard_controller) restent à eux.
export default class extends Controller {
  static targets = ["item", "detail", "meilleure", "ecarter", "creer"]

  connect() {
    this.onKey = this.handle.bind(this)
    document.addEventListener("keydown", this.onKey)
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKey)
  }

  // Le lien de la file charge le détail dans le frame : on marque tout de suite
  // le mouvement choisi, sans attendre la réponse.
  choisir(event) {
    this.marquer(event.currentTarget)
  }

  handle(e) {
    if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey || e.defaultPrevented) return
    if (this.enSaisie(e.target)) return
    if (document.querySelector("[data-testid=reconcile-modal], dialog[open]")) return

    switch (e.key) {
      case "j": case "J": e.preventDefault(); this.deplacer(1); break
      case "k": case "K": e.preventDefault(); this.deplacer(-1); break
      case "e": case "E": this.soumettre(this.hasEcarterTarget && this.ecarterTarget, e); break
      case "n": case "N": if (this.hasCreerTarget) { e.preventDefault(); this.creerTarget.click() } break
      case "Enter":
        // Entrée sur un lien ou un bouton focalisé garde son sens natif.
        if (e.target.closest("a, button, summary")) return
        this.soumettre(this.hasMeilleureTarget && this.meilleureTarget, e)
        break
    }
  }

  deplacer(pas) {
    const items = this.itemTargets
    if (items.length === 0) return
    const courant = items.findIndex((i) => i.getAttribute("aria-current") === "true")
    const cible = items[Math.min(Math.max(courant + pas, 0), items.length - 1)]
    if (!cible || cible === items[courant]) return
    cible.click()
    cible.scrollIntoView({ block: "nearest" })
  }

  marquer(element) {
    this.itemTargets.forEach((i) => i.removeAttribute("aria-current"))
    element.setAttribute("aria-current", "true")
  }

  soumettre(bouton, e) {
    if (!bouton) return
    e.preventDefault()
    const form = bouton.closest("form")
    form ? form.requestSubmit(bouton) : bouton.click()
  }

  enSaisie(el) {
    return el instanceof HTMLElement &&
      (el.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(el.tagName) || el.closest("lexxy-editor, trix-editor"))
  }
}
