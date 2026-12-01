import { Controller } from "@hotwired/stimulus"

// Bloc « En publiant, prévenir… » (Docs & Files, art. 1079/1078) : révèle la liste
// des membres à cocher uniquement quand on choisit « des personnes précises ».
export default class extends Controller {
  static targets = ["picker"]

  toggle() {
    const mode = this.element.querySelector('input[name="notify"]:checked')
    const selected = mode && mode.value === "selected"
    if (this.hasPickerTarget) this.pickerTarget.hidden = !selected
  }
}
