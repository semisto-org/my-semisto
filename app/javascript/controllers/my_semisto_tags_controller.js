import { Controller } from "@hotwired/stimulus"

// Compétences (ISC-278) — zone de tags : Entrée ou virgule ajoute, × retire.
// Chaque tag pose un <input type="hidden" name="member[expertise][]"> pour la
// soumission classique (multipart) du formulaire.
export default class extends Controller {
  static targets = ["input", "list"]
  static values = { name: String }

  keydown(event) {
    if (event.key === "Enter" || event.key === ",") {
      event.preventDefault()
      this.commit()
    }
  }

  commit() {
    const value = this.inputTarget.value.replace(/,+$/, "").trim()
    if (value === "") return
    if (this.existing().includes(value.toLowerCase())) {
      this.inputTarget.value = ""
      return
    }
    this.listTarget.insertAdjacentHTML("beforeend", this.tagHTML(value))
    this.inputTarget.value = ""
  }

  remove(event) {
    event.target.closest("[data-tag]").remove()
  }

  existing() {
    return Array.from(this.listTarget.querySelectorAll("input")).map((input) => input.value.toLowerCase())
  }

  tagHTML(value) {
    const safe = value
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
    return `
      <span class="my-tag" data-tag>
        <input type="hidden" name="${this.nameValue}" value="${safe}">
        <span>${safe}</span>
        <button type="button" data-action="my-semisto-tags#remove" aria-label="×">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg>
        </button>
      </span>`
  }
}
