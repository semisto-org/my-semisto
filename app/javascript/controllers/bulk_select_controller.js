import { Controller } from "@hotwired/stimulus"

// Sélection multiple réutilisable : coche des lignes/cartes pour révéler une barre
// d'actions groupées. Les cases sont reliées au formulaire d'action via l'attribut
// form= (association native HTML) ; le contrôleur ne gère que l'UI de sélection.
export default class extends Controller {
  static targets = ["checkbox", "bar", "count", "selectAll", "moveTarget", "dropzone"]

  connect() {
    this.sync()
    this.lastIndex = null
  }

  // ISC-154 — Maj+clic prend une PLAGE, du dernier élément coché à celui-ci.
  // Le clic simple mémorise sa position, qui devient l'ancre de la plage suivante.
  toggle(event) {
    const boxes = this.checkboxTargets
    const index = boxes.indexOf(event.target)
    if (event.shiftKey && this.lastIndex !== null && index >= 0) {
      const [from, to] = [this.lastIndex, index].sort((a, b) => a - b)
      for (let i = from; i <= to; i++) boxes[i].checked = event.target.checked
    }
    if (index >= 0) this.lastIndex = index
    this.sync()
  }

  // Écart assumé (rebase 2026-08-04) : le glisser-vers-dossier de la PR
  // d'origine est retiré. Main épingle « hors tri manuel, rien n'est
  // traînable » (vault_manual_sort_test) — décision livrée qui prime ; le
  // déplacement groupé passe par la cible + « Déplacer » de la barre.

  get selectedCount() {
    return this.hasCheckboxTarget ? this.checkboxTargets.filter((cb) => cb.checked).length : 0
  }

  toggleAll(event) {
    const on = event.target.checked
    this.checkboxTargets.forEach((cb) => { cb.checked = on })
    this.sync()
  }

  clear() {
    this.checkboxTargets.forEach((cb) => { cb.checked = false })
    if (this.hasSelectAllTarget) this.selectAllTarget.checked = false
    this.sync()
  }

  sync() {
    const selected = this.hasCheckboxTarget
      ? this.checkboxTargets.filter((cb) => cb.checked).length
      : 0
    if (this.hasCountTarget) this.countTarget.textContent = selected
    if (this.hasBarTarget) this.barTarget.hidden = selected === 0
    if (this.hasSelectAllTarget && this.hasCheckboxTarget && this.checkboxTargets.length) {
      this.selectAllTarget.checked = selected === this.checkboxTargets.length
      this.selectAllTarget.indeterminate = selected > 0 && selected < this.checkboxTargets.length
    }
  }
}
