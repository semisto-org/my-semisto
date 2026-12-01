import { Controller } from "@hotwired/stimulus"

// 2026-10-28 — les journées du formulaire « Nouvelle activité » d'Academy.
//
// « + Ajouter une journée » clone le gabarit et le date du LENDEMAIN de la
// dernière journée, aux mêmes heures : une formation de trois jours se saisit
// en une date et deux clics. « ✕ » retire la rangée. Sans JavaScript, la
// première rangée suffit à créer une session d'une journée.
export default class extends Controller {
  static targets = ["rows", "template", "date"]

  add(event) {
    event.preventDefault()
    const rows = this.rowsTarget.querySelectorAll("[data-session-day]")
    const last = rows[rows.length - 1]
    this.rowsTarget.appendChild(this.templateTarget.content.cloneNode(true))
    const added = this.rowsTarget.lastElementChild
    if (!last) return

    const [lastDate, lastStart, lastEnd] = last.querySelectorAll("input")
    const [date, start, end] = added.querySelectorAll("input")
    start.value = lastStart.value
    end.value = lastEnd.value
    if (lastDate.value) {
      const next = new Date(`${lastDate.value}T12:00:00`)
      next.setDate(next.getDate() + 1)
      date.value = next.toISOString().slice(0, 10)
    }
  }

  remove(event) {
    event.preventDefault()
    event.target.closest("[data-session-day]")?.remove()
  }
}
