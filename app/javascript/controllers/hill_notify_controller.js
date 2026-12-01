import { Controller } from "@hotwired/stimulus"

// Reveals the per-person picker only when "Everyone I select…" is chosen (ISC-140).
export default class extends Controller {
  static targets = ["people"]

  toggle(event) {
    if (!this.hasPeopleTarget) return
    this.peopleTarget.hidden = event.target.value !== "selected"
  }
}
