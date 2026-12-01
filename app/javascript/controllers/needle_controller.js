import { Controller } from "@hotwired/stimulus"

// Project-health "Needle" dropdown: the colored status pill toggles a panel
// with the three status options (radio + check) and an optional note. Esc and
// outside-click close it. Turbo-friendly — re-binds on connect after the
// turbo_stream replace swaps the #project_needle frame.
export default class extends Controller {
  static targets = ["panel", "trigger"]

  toggle(event) {
    event.preventDefault()
    this.isOpen ? this.close() : this.open()
  }

  open() {
    this.panelTarget.hidden = false
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "true")
  }

  close() {
    this.panelTarget.hidden = true
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "false")
  }

  get isOpen() {
    return this.hasPanelTarget && !this.panelTarget.hidden
  }

  closeOnEsc(event) {
    if (event.key === "Escape") this.close()
  }

  closeOnOutside(event) {
    if (this.isOpen && !this.element.contains(event.target)) this.close()
  }
}
