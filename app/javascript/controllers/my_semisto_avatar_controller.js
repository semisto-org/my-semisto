import { Controller } from "@hotwired/stimulus"

// Photo de profil (ISC-278) — « Changer la photo »/overlay caméra ouvrent le
// sélecteur de fichier, avec aperçu client immédiat (masque les initiales de repli).
export default class extends Controller {
  static targets = ["input", "image", "initials"]

  open(event) {
    event.preventDefault()
    this.inputTarget.click()
  }

  preview() {
    const file = this.inputTarget.files && this.inputTarget.files[0]
    if (!file) return
    const url = URL.createObjectURL(file)
    if (this.hasImageTarget) {
      this.imageTarget.src = url
      this.imageTarget.classList.remove("hidden")
    }
    if (this.hasInitialsTarget) this.initialsTarget.classList.add("hidden")
  }
}
