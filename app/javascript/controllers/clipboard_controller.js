import { Controller } from "@hotwired/stimulus"

// Copies the public-link URL to the clipboard and flashes a "Copied" label.
// Falls back to selecting the field if the Clipboard API is unavailable.
//
// Icon-only buttons (2026-10-21, lien Google Meet) have no label to rewrite:
// they swap an `idle` icon for a `done` one (a check mark) for the same 1.5 s,
// and expose the "Copié" state through `data-copied` and the button's tooltip.
export default class extends Controller {
  static targets = ["source", "label", "idle", "done", "button"]
  static values = { copied: { type: String, default: "Copié ✓" } }

  async copy() {
    const text = this.sourceTarget.value
    try {
      await navigator.clipboard.writeText(text)
    } catch {
      this.sourceTarget.select()
      document.execCommand("copy")
    }
    if (this.hasLabelTarget) {
      const original = this.labelTarget.textContent
      this.labelTarget.textContent = this.copiedValue
      setTimeout(() => { this.labelTarget.textContent = original }, 1500)
    }
    if (this.hasDoneTarget) this.#flashIcon()
  }

  #flashIcon() {
    clearTimeout(this.iconTimer)
    const button = this.hasButtonTarget ? this.buttonTarget : null
    const title = button?.dataset.titleIdle ?? button?.title
    if (button) { button.dataset.titleIdle = title; button.title = this.copiedValue }
    this.element.dataset.copied = "true"
    this.idleTargets.forEach((el) => el.classList.add("hidden"))
    this.doneTargets.forEach((el) => el.classList.remove("hidden"))
    this.iconTimer = setTimeout(() => {
      if (button) button.title = title
      delete this.element.dataset.copied
      this.idleTargets.forEach((el) => el.classList.remove("hidden"))
      this.doneTargets.forEach((el) => el.classList.add("hidden"))
    }, 1500)
  }

  disconnect() { clearTimeout(this.iconTimer) }
}
