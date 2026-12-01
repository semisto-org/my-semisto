import { Controller } from "@hotwired/stimulus"

// Affiche le callout « Nouvelles du mois » quand cette catégorie est choisie
// dans le select de catégorie d'un composeur de message.
export default class extends Controller {
  static targets = ["select", "notice"]
  static values = { id: String }

  connect() { this.toggle() }

  toggle() {
    if (!this.hasSelectTarget || !this.hasNoticeTarget) return
    this.noticeTarget.classList.toggle("hidden", this.selectTarget.value !== this.idValue)
  }
}
