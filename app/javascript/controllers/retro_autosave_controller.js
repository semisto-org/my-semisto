import { Controller } from "@hotwired/stimulus"

// L'outil « Rétrospective » (2026-10-27) — la page se remplit EN SÉANCE : chaque
// champ s'enregistre seul, sans bouton. On envoie le formulaire de la section
// (PATCH JSON) une seconde après la dernière frappe, et tout de suite quand on
// quitte le champ. L'indicateur de la page passe « Enregistrement… » →
// « Enregistré » ; un échec se voit (⚠︎).
export default class extends Controller {
  queue() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.save(), 1000)
  }

  save() {
    clearTimeout(this.timer)
    this.timer = null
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

  disconnect() {
    // Une frappe en attente part avant qu'on quitte la page.
    if (this.timer) this.save()
  }

  paint(state) {
    const el = document.querySelector("[data-testid=retro-save-state]")
    if (!el) return
    el.textContent = state === "saving" ? el.dataset.savingText : state === "saved" ? el.dataset.savedText : "⚠︎"
    el.classList.toggle("text-danger-600", state === "error")
  }
}
