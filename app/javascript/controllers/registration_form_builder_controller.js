import { Controller } from "@hotwired/stimulus"

// 2026-11-27 — l'éditeur du formulaire d'inscription publique d'un événement
// (inspiré de Tally). Ajoute un bloc de champ depuis le <template>, le déplace,
// le retire, et montre la zone « options » pour les champs à choix. Avant
// l'envoi, chaque bloc reçoit sa position : le serveur range les champs dans
// cet ordre.
const CHOICE_KINDS = ["single_choice", "multiple_choice", "dropdown"]

export default class extends Controller {
  static targets = ["list", "template", "field"]

  add(event) {
    const kind = event.currentTarget.dataset.kind
    const id = `f_${Math.random().toString(36).slice(2, 10).padEnd(8, "0")}`
    const html = this.templateTarget.innerHTML.replaceAll("__ID__", id)
    this.listTarget.insertAdjacentHTML("beforeend", html)
    const block = this.listTarget.lastElementChild
    const select = block.querySelector("select")
    if (select) select.value = kind
    this.#toggleOptions(block, kind)
    this.renumber()
    block.querySelector("input[type=text]")?.focus()
  }

  remove(event) {
    event.currentTarget.closest("[data-registration-form-builder-target=field]")?.remove()
    this.renumber()
  }

  moveUp(event) {
    const block = this.#block(event)
    const prev = block.previousElementSibling
    if (prev) this.listTarget.insertBefore(block, prev)
    this.renumber()
  }

  moveDown(event) {
    const block = this.#block(event)
    const next = block.nextElementSibling
    if (next) this.listTarget.insertBefore(next, block)
    this.renumber()
  }

  kindChanged(event) {
    this.#toggleOptions(this.#block(event), event.currentTarget.value)
  }

  renumber() {
    this.fieldTargets.forEach((block, index) => {
      const position = block.querySelector("[data-position]")
      if (position) position.value = index
    })
  }

  #block(event) {
    return event.currentTarget.closest("[data-registration-form-builder-target=field]")
  }

  #toggleOptions(block, kind) {
    block.querySelector("[data-options]")?.classList.toggle("hidden", !CHOICE_KINDS.includes(kind))
  }
}
