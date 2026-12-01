import { Controller } from "@hotwired/stimulus"

// Upload de documents My Semisto — contrôle la limite de 200 Mo AVANT l'envoi
// (le serveur re-vérifie de toute façon : la constante MAX_FILE_BYTES est partagée).
// Bloque la soumission et affiche le message FR exact si un fichier dépasse.
export default class extends Controller {
  static targets = ["input", "form"]
  static values = { maxBytes: Number, tooLarge: String, noFile: String }

  connect() {
    this.element.addEventListener("submit", this.guard)
  }

  disconnect() {
    this.element.removeEventListener("submit", this.guard)
  }

  guard = (event) => {
    const files = this.hasInputTarget ? Array.from(this.inputTarget.files) : []
    if (files.length === 0) {
      event.preventDefault()
      window.alert(this.noFileValue)
      return
    }
    const tooBig = files.find((file) => file.size > this.maxBytesValue)
    if (tooBig) {
      event.preventDefault()
      window.alert(this.tooLargeValue.replace("§NAME§", tooBig.name))
    }
  }

  // Retour immédiat au changement de sélection (feedback avant submit).
  validateFiles() {
    const files = this.hasInputTarget ? Array.from(this.inputTarget.files) : []
    const tooBig = files.find((file) => file.size > this.maxBytesValue)
    if (tooBig) window.alert(this.tooLargeValue.replace("§NAME§", tooBig.name))
  }
}
