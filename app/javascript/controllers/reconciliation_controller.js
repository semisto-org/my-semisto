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
  static targets = ["item", "detail", "best", "dismiss", "create"]

  connect() {
    this.onKey = this.handle.bind(this)
    document.addEventListener("keydown", this.onKey)
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKey)
  }

  // Le lien de la file charge le détail dans le frame : on marque tout de suite
  // le mouvement choisi, sans attendre la réponse.
  choose(event) {
    this.mark(event.currentTarget)
  }

  handle(e) {
    if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey || e.defaultPrevented) return
    if (this.editing(e.target)) return
    if (document.querySelector("[data-testid=reconcile-modal], dialog[open]")) return

    switch (e.key) {
      case "j": case "J": e.preventDefault(); this.move(1); break
      case "k": case "K": e.preventDefault(); this.move(-1); break
      case "e": case "E": this.submitForm(this.hasDismissTarget && this.dismissTarget, e); break
      case "n": case "N": if (this.hasCreateTarget) { e.preventDefault(); this.createTarget.click() } break
      case "Enter":
        // Entrée sur un lien ou un bouton focalisé garde son sens natif.
        if (e.target.closest("a, button, summary")) return
        this.submitForm(this.hasBestTarget && this.bestTarget, e)
        break
    }
  }

  move(pas) {
    const items = this.itemTargets
    if (items.length === 0) return
    const current = items.findIndex((i) => i.getAttribute("aria-current") === "true")
    const target = items[Math.min(Math.max(current + pas, 0), items.length - 1)]
    if (!target || target === items[current]) return
    target.click()
    target.scrollIntoView({ block: "nearest" })
  }

  mark(element) {
    this.itemTargets.forEach((i) => i.removeAttribute("aria-current"))
    element.setAttribute("aria-current", "true")
  }

  submitForm(button, e) {
    if (!button) return
    e.preventDefault()
    const form = button.closest("form")
    form ? form.requestSubmit(button) : button.click()
  }

  editing(el) {
    return el instanceof HTMLElement &&
      (el.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(el.tagName) || el.closest("lexxy-editor, trix-editor"))
  }
}
