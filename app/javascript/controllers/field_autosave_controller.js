import { Controller } from "@hotwired/stimulus"

// 7b.4-V1.x T1 (ISC-512/514) — autosave d'un champ de l'amont : PATCH JSON sans
// rechargement (le focus et le scroll restent), l'indicateur de la page passe
// Enregistrement… → Enregistré. Même parti pris que le tableur vivant T4a : on
// n'affiche jamais de bouton Sauver, et un échec se voit.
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
    }).then((r) => {
      this.paint(r.ok ? "saved" : "error")
      if (r.ok) return r.json().catch(() => null)
      return null
    }).then((data) => this.syncCounters(data))
      .catch(() => this.paint("error"))
  }

  paint(state) {
    const el = document.querySelector("[data-testid=analysis-save-state]")
    if (!el) return
    if (!this.constructor.savedText) this.constructor.savedText = el.textContent.trim()
    if (state === "saving") el.textContent = el.dataset.savingText || "…"
    else if (state === "saved") el.textContent = this.constructor.savedText
    else el.textContent = "⚠︎"
  }

  // Les compteurs viennent du serveur DÉJÀ RÉDIGÉS (« 1 réponse », « 3
  // réponses ») : le pluriel est une affaire de i18n, pas de JavaScript.
  syncCounters(data) {
    if (!data) return
    this.setCounter("analysis-completion", data.completion_label)
    this.setCounter("interview-answered", data.answered_label)
    // Le compteur de la section en cours (« 2/5 ») — même principe : le texte
    // vient rédigé du serveur, le JS ne fait que le poser et rendre la teinte
    // cohérente avec le passage de zéro à non-zéro.
    if (data.section && data.section_count_label) {
      const el = document.querySelector(`[data-testid="analysis-section-count-${data.section}"]`)
      if (el) {
        el.textContent = data.section_count_label
        el.classList.toggle("text-loam-300", !data.section_filled)
        el.classList.toggle("text-brand-600", !!data.section_filled)
      }
    }
  }

  setCounter(testid, label) {
    if (label === undefined) return
    const el = document.querySelector(`[data-testid=${testid}]`)
    if (el) el.textContent = label
  }
}
