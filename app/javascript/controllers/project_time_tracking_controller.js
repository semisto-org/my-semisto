import { Controller } from "@hotwired/stimulus"

// « Ce projet doit avoir des timesheets » (Nouveau projet) : la case suit le
// type choisi — cochée pour un design, qui naît pointable (#1284) — tant que
// la personne ne l'a pas touchée elle-même.
export default class extends Controller {
  static targets = ["checkbox"]

  touch() {
    this.touched = true
  }

  kindChanged(event) {
    if (this.touched || !this.hasCheckboxTarget) return
    this.checkboxTarget.checked = event.target.value === "design"
  }
}
