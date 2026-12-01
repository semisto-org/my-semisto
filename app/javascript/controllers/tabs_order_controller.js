import { Controller } from "@hotwired/stimulus"

// L'ordre des onglets d'un projet, dans « Réglages du projet » (2026-10-28).
// Chaque ligne porte un champ caché `tabs[ID][position]` ; on déplace les
// lignes (glisser-déposer, ou les flèches pour le clavier) puis on réécrit les
// positions dans l'ordre du DOM. Rien n'est envoyé ici : c'est « Enregistrer »
// qui pose l'ordre, avec les noms et l'affichage.
export default class extends Controller {
  static targets = ["list", "row", "position"]

  up(event) {
    const row = event.currentTarget.closest("[data-tabs-order-target='row']")
    if (row.previousElementSibling) row.parentNode.insertBefore(row, row.previousElementSibling)
    this.renumber()
    event.currentTarget.focus()
  }

  down(event) {
    const row = event.currentTarget.closest("[data-tabs-order-target='row']")
    if (row.nextElementSibling) row.parentNode.insertBefore(row.nextElementSibling, row)
    this.renumber()
    event.currentTarget.focus()
  }

  dragStart(event) {
    // Un glisser parti d'un champ de saisie sélectionne du texte, il ne
    // déplace pas la ligne.
    if (event.target.closest("input, button, a")) return
    this.dragged = event.currentTarget
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "")
    this.dragged.classList.add("opacity-50")
  }

  dragOver(event) {
    if (!this.dragged) return
    event.preventDefault()
    const row = event.currentTarget
    if (row === this.dragged) return
    const { top, height } = row.getBoundingClientRect()
    const after = event.clientY > top + height / 2
    row.parentNode.insertBefore(this.dragged, after ? row.nextElementSibling : row)
  }

  drop(event) {
    event.preventDefault()
    this.renumber()
  }

  dragEnd() {
    this.dragged?.classList.remove("opacity-50")
    this.dragged = null
    this.renumber()
  }

  renumber() {
    this.rowTargets.forEach((row, index) => {
      const field = row.querySelector("[data-tabs-order-target='position']")
      if (field) field.value = index
    })
  }
}
