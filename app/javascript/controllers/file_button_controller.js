import { Controller } from "@hotwired/stimulus"

// Styled file picker: the raw <input type=file> is visually hidden (sr-only) and
// a labelled button stands in. On change, reflect the chosen filename(s).
export default class extends Controller {
  static targets = ["input", "label"]
  static values = { default: String }

  update() {
    const files = this.inputTarget.files
    this.labelTarget.textContent = files && files.length
      ? (files.length > 1 ? `${files.length} fichiers` : files[0].name)
      : this.defaultValue
  }
}
