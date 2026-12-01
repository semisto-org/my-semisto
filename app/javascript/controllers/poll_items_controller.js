import { Controller } from "@hotwired/stimulus"

// Sondages Academy (2026-10-22) — les lignes d'un sondage : ses créneaux (date
// + plage horaire) ou ses questions. « Ajouter » clone le gabarit ; pour des
// dates, la nouvelle ligne reprend le lendemain de la dernière et ses heures,
// le cas courant (« samedi ou dimanche ? »). « Retirer » enlève la ligne : le
// serveur supprime ce qui n'est plus envoyé.
export default class extends Controller {
  static targets = ["list", "template", "row"]

  add(event) {
    event?.preventDefault()
    const html = this.templateTarget.innerHTML.replaceAll("__INDEX__", `n${Date.now()}`)
    const last = this.rowTargets.at(-1)
    this.listTarget.insertAdjacentHTML("beforeend", html)
    const row = this.rowTargets.at(-1)
    if (last) this.continueFrom(last, row)
    row.querySelector("input")?.focus()
  }

  remove(event) {
    event.preventDefault()
    event.currentTarget.closest("[data-poll-items-target='row']")?.remove()
  }

  continueFrom(previous, row) {
    const date = previous.querySelector("input[type='date']")?.value
    const next = row.querySelector("input[type='date']")
    if (!date || !next) return

    const day = new Date(`${date}T12:00:00`)
    day.setDate(day.getDate() + 1)
    next.value = day.toISOString().slice(0, 10)
    previous.querySelectorAll("input[type='time']").forEach((input, i) => {
      const target = row.querySelectorAll("input[type='time']")[i]
      if (target) target.value = input.value
    })
  }
}
