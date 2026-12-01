import { Controller } from "@hotwired/stimulus"

// Lignes de ventilation d'une dépense par projet (nested fields). « Ajouter »
// clone le template (clé NEW_RECORD → horodatage unique) ; « Retirer » supprime
// la ligne (ou coche _destroy si elle est déjà persistée).
export default class extends Controller {
  static targets = ["rows", "template"]

  add(event) {
    event.preventDefault()
    const html = this.templateTarget.innerHTML.replaceAll("NEW_RECORD", Date.now().toString())
    this.rowsTarget.insertAdjacentHTML("beforeend", html)
  }

  remove(event) {
    event.preventDefault()
    const row = event.target.closest("[data-allocation-row]")
    const destroyField = row.querySelector("input[name*='_destroy']")
    if (destroyField) {
      destroyField.value = "1"
      row.hidden = true
    } else {
      row.remove()
    }
  }
}
