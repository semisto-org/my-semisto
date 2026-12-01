import { Controller } from "@hotwired/stimulus"

// 2026-11-03 — Food Forest Heroes : les lignes d'une mission (résultats
// attendus, indicateurs, photos légendées). « Ajouter » clone le gabarit,
// « Retirer » enlève la ligne (le serveur supprime ce qui n'est plus envoyé),
// « Monter » et « Descendre » changent l'ordre, qui est l'ordre d'affichage.
// Une photo choisie s'affiche aussitôt en vignette.
export default class extends Controller {
  static targets = ["list", "template", "row"]

  add(event) {
    event?.preventDefault()
    const html = this.templateTarget.innerHTML.replaceAll("__INDEX__", `n${Date.now()}${Math.floor(Math.random() * 1000)}`)
    this.listTarget.insertAdjacentHTML("beforeend", html)
    const row = this.rowTargets.at(-1)
    const input = row.querySelector("input[type='file']") || row.querySelector("input[type='text']")
    if (input?.type === "file") input.click()
    else input?.focus()
  }

  remove(event) {
    event.preventDefault()
    this.rowOf(event)?.remove()
  }

  up(event) {
    event.preventDefault()
    const row = this.rowOf(event)
    const previous = row?.previousElementSibling
    if (previous) previous.before(row)
  }

  down(event) {
    event.preventDefault()
    const row = this.rowOf(event)
    const next = row?.nextElementSibling
    if (next) next.after(row)
  }

  preview(event) {
    const file = event.target.files?.[0]
    const img = this.rowOf(event)?.querySelector("[data-mission-rows-preview]")
    if (!file || !img) return
    img.src = URL.createObjectURL(file)
    img.classList.remove("hidden")
  }

  rowOf(event) {
    return event.currentTarget.closest("[data-mission-rows-target='row']")
  }
}
