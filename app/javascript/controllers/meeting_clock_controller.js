import { Controller } from "@hotwired/stimulus"

// T3 Réunions (ISC-823/828) — l'horloge de la réunion. Recalcule un libellé de
// durée écoulée depuis `since` (« 42 min », « 1 h 05 ») et le coule dans le
// gabarit `label` (le « {duration} » y marque sa place). Tick à la demi-minute :
// l'affichage est à la minute, personne ne verra le joint. `limitMinutes` +
// `overClass` : le ton ambre du dépassement (ISC-828), posé/retiré au tick —
// le serveur rend l'état initial, l'horloge le garde vrai.
export default class extends Controller {
  static values = {
    since: String,
    label: { type: String, default: "{duration}" },
    limitMinutes: { type: Number, default: 0 },
    overClass: String,
    // Retouche Michael (2026-09-21) : un second seuil, AVANT la limite — « à
    // cinq minutes de la fin », en orange ; le dépassement passe au rouge.
    warnMinutes: { type: Number, default: 0 },
    warnClass: String
  }

  connect() {
    this.tick()
    this.timer = setInterval(() => this.tick(), 30000)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  tick() {
    const minutes = Math.max(0, Math.floor((Date.now() - new Date(this.sinceValue).getTime()) / 60000))
    this.element.textContent = this.labelValue.replace("{duration}", this.#format(minutes))
    if (this.limitMinutesValue > 0 && this.hasOverClassValue) {
      const overflows = minutes > this.limitMinutesValue
      this.element.classList.toggle(this.overClassValue, overflows)
      if (this.hasWarnClassValue) this.element.classList.toggle(this.warnClassValue, !overflows && minutes >= this.warnMinutesValue)
    }
  }

  #format(minutes) {
    if (minutes < 60) return `${minutes} min`
    const h = Math.floor(minutes / 60)
    const m = String(minutes % 60).padStart(2, "0")
    return `${h} h ${m}`
  }
}
