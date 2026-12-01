import { Controller } from "@hotwired/stimulus"

// Live countdown to an imminent event start (ISC-57). Ticks every second.
export default class extends Controller {
  static values = { at: String }

  connect() {
    this.tick()
    this.timer = setInterval(() => this.tick(), 1000)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  tick() {
    const diff = new Date(this.atValue) - new Date()
    if (diff <= 0) {
      this.element.textContent = this.element.dataset.startedLabel || "maintenant"
      return
    }
    const totalMin = Math.floor(diff / 60000)
    const h = Math.floor(totalMin / 60)
    const m = totalMin % 60
    const s = Math.floor((diff % 60000) / 1000)
    this.element.textContent = h > 0
      ? `${h} h ${m.toString().padStart(2, "0")} min`
      : `${m} min ${s.toString().padStart(2, "0")} s`
  }
}
