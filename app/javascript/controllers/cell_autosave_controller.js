import { Controller } from "@hotwired/stimulus"

// 7b.4-V1 T4 (ISC-489) — autosave d'une cellule du tableur vivant : PATCH JSON
// sans rechargement (le focus et le scroll restent), l'indicateur du header
// passe Enregistrement… → Enregistré. La densité cible met à jour l'espacement
// voisin (100/√d) sans attendre le serveur.
export default class extends Controller {
  save(event) {
    const form = this.element
    this.paintState("saving")
    fetch(form.action, {
      method: "PATCH",
      headers: {
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body: new FormData(form)
    }).then((r) => this.paintState(r.ok ? "saved" : "error"))
      .catch(() => this.paintState("error"))
    this.syncSpacing(event.target)
  }

  paintState(state) {
    const span = document.querySelector("[data-testid=save-state] span")
    if (!span) return
    if (!this.constructor.savedText) this.constructor.savedText = span.textContent
    if (state === "saving") span.textContent = span.dataset.savingText || "…"
    else if (state === "saved") span.textContent = this.constructor.savedText
    else span.textContent = "⚠︎"
  }

  syncSpacing(input) {
    const id = input.dataset.cellAutosaveSpacingForValue
    if (!id) return
    const cell = document.querySelector(`[data-spacing-for="${CSS.escape(id)}"]`)
    if (!cell) return
    const d = Number(input.value)
    cell.textContent = d > 0 ? `${Math.round(100 / Math.sqrt(d))} cm` : "–"
  }
}
