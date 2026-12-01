import { Controller } from "@hotwired/stimulus"

// Toggle « Visible dans l'annuaire » (ISC-279) — bascule l'UI IMMÉDIATEMENT
// (optimiste), PATCH en arrière-plan, et revient en arrière si le serveur refuse.
export default class extends Controller {
  static targets = ["switch", "status"]
  static values = { url: String, on: String, off: String, saving: String }

  toggle() {
    const next = this.switchTarget.dataset.on !== "true"
    this.paint(next)
    this.statusTarget.textContent = this.savingValue

    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "X-CSRF-Token": this.csrf(),
        "Content-Type": "application/json",
        Accept: "application/json"
      },
      body: JSON.stringify({ visible_in_directory: next })
    })
      .then((response) => {
        if (!response.ok) throw new Error("rejected")
        this.setStatus(next)
      })
      .catch(() => {
        this.paint(!next) // rollback
        this.setStatus(!next)
      })
  }

  paint(on) {
    this.switchTarget.dataset.on = on ? "true" : "false"
    this.switchTarget.setAttribute("aria-checked", on ? "true" : "false")
  }

  setStatus(on) {
    this.statusTarget.textContent = on ? this.onValue : this.offValue
  }

  csrf() {
    const meta = document.querySelector("meta[name='csrf-token']")
    return meta ? meta.content : ""
  }
}
