import { Controller } from "@hotwired/stimulus"

// Planto — pilote d'un TABLEUR (genres / espèces / variétés).
// Rôle : sélection de lignes pour l'édition en lot (barre batch), recherche
// debouncée et auto-submit des filtres. Les cases de ligne sont déjà reliées au
// form « planto-batch » via l'attribut form= (association native HTML) : le
// contrôleur ne réinjecte donc PAS les ids, il ne gère que l'UI de sélection.
export default class extends Controller {
  static targets = ["batchBar", "checkbox", "count", "selectAll", "filterForm", "search"]
  static values = { editable: Boolean }

  connect() {
    this.syncBar()
  }

  // Une case de ligne a changé.
  toggle() {
    this.syncBar()
  }

  // « Tout sélectionner » (en-tête) coche/décoche toutes les lignes.
  toggleAll(event) {
    const on = event.target.checked
    this.checkboxTargets.forEach((cb) => { cb.checked = on })
    this.syncBar()
  }

  // Annule la sélection en cours.
  clearSelection() {
    this.checkboxTargets.forEach((cb) => { cb.checked = false })
    if (this.hasSelectAllTarget) this.selectAllTarget.checked = false
    this.syncBar()
  }

  // Recherche : soumission différée (300 ms) du formulaire de filtres (GET Turbo).
  debouncedSubmit() {
    clearTimeout(this._debounce)
    this._debounce = setTimeout(() => this.submitFilters(), 300)
  }

  // Changement d'un select de filtre → soumission immédiate.
  submitFilters() {
    if (this.hasFilterFormTarget) this.filterFormTarget.requestSubmit()
  }

  // ISC-806 — navigation clavier façon tableur : les flèches déplacent le FOCUS
  // de cellule en cellule (liens d'édition réels — Entrée ouvre donc l'édition
  // par activation native, Échap est géré par la cellule). On requête le DOM à
  // chaque touche : après une édition, le frame s'est rechargé et tout état
  // mémorisé serait périmé.
  navigate(event) {
    if (!["ArrowRight", "ArrowLeft", "ArrowDown", "ArrowUp"].includes(event.key)) return
    const target = event.target
    if (target.matches("input, select, textarea")) return
    const link = target.closest("a[data-testid^='cell-']")
    if (!link) return

    const row = link.closest("tr")
    const cells = this.cellLinks(row)
    const col = cells.indexOf(link)
    let next = null
    if (event.key === "ArrowRight") next = cells[col + 1]
    if (event.key === "ArrowLeft") next = cells[col - 1]
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      const rows = Array.from(this.element.querySelectorAll("[data-testid=planto-row]"))
      const sibling = rows[rows.indexOf(row) + (event.key === "ArrowDown" ? 1 : -1)]
      if (sibling) next = this.cellLinks(sibling)[col]
    }
    if (!next) return
    event.preventDefault()
    next.focus()
  }

  cellLinks(row) {
    return Array.from(row.querySelectorAll("a[data-testid^='cell-']"))
  }

  // — privé —

  syncBar() {
    const selected = this.hasCheckboxTarget
      ? this.checkboxTargets.filter((cb) => cb.checked).length
      : 0
    if (this.hasCountTarget) this.countTarget.textContent = selected
    if (this.hasBatchBarTarget) this.batchBarTarget.hidden = selected === 0
    if (this.hasSelectAllTarget && this.hasCheckboxTarget && this.checkboxTargets.length) {
      this.selectAllTarget.checked = selected === this.checkboxTargets.length
      this.selectAllTarget.indeterminate = selected > 0 && selected < this.checkboxTargets.length
    }
  }
}
