import { Controller } from "@hotwired/stimulus"

// 2026-10-28 — formulaire de facture : quand le client change (sélecteur de
// contact), recharge le résumé de sa fiche (n° de TVA, adresse, email) dans la
// frame `sales-invoice-buyer`. Sans client : la frame se vide.
export default class extends Controller {
  static targets = ["frame"]
  static values = { url: String }

  reload(event) {
    const select = event.target
    if (!(select instanceof HTMLSelectElement) || !select.name.endsWith("[contact_id]")) return
    const id = select.value
    if (id) {
      this.frameTarget.src = this.urlValue.replace("ID", encodeURIComponent(id))
    } else {
      this.frameTarget.removeAttribute("src")
      this.frameTarget.replaceChildren()
    }
  }
}
