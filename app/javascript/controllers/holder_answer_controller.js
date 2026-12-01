import { Controller } from "@hotwired/stimulus"

// 7b.4-V1.x T4 (ISC-519, D8) — le porteur répond depuis My Semisto : PATCH JSON
// sans rechargement, indicateur Enregistrement… → Enregistré. Aucun bouton
// « Envoyer » : ce qu'il écrit est déjà arrivé chez la personne qui dessine.
export default class extends Controller {
  save() {
    const form = this.element
    this.paint("saving")
    fetch(form.action, {
      method: "PATCH",
      headers: {
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body: new FormData(form)
    }).then((r) => this.paint(r.ok ? "saved" : "error"))
      .catch(() => this.paint("error"))
  }

  paint(state) {
    const el = document.querySelector("[data-testid=design-save-state]")
    if (!el) return
    if (!this.constructor.savedText) this.constructor.savedText = el.textContent.trim()
    if (state === "saving") el.textContent = el.dataset.savingText || "…"
    else if (state === "saved") el.textContent = this.constructor.savedText
    else el.textContent = "⚠︎"
  }
}
