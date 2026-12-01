import { Controller } from "@hotwired/stimulus"

// Signale au serveur qu'on écrit dans ce salon ou cette conversation, pour
// que l'icône Pings des autres s'anime (Michael, 2026-10-05). Une frappe sur
// trois secondes suffit : l'indicateur d'en face reste allumé six secondes.
export default class extends Controller {
  static values = { url: String }

  signaler(event) {
    if (["Enter", "Escape", "Tab", "Shift", "Meta", "Control", "Alt"].includes(event.key)) return
    const maintenant = Date.now()
    if (this.dernier && maintenant - this.dernier < 3000) return
    this.dernier = maintenant

    const jeton = document.querySelector("meta[name=csrf-token]")?.content
    fetch(this.urlValue, { method: "POST", headers: { "X-CSRF-Token": jeton }, credentials: "same-origin" }).catch(() => {})
  }
}
