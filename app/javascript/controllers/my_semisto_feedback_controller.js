import { Controller } from "@hotwired/stimulus"

// Avis de séance (ISC-270) — 5 étoiles cliquables + boutons Oui/Non, avec
// validation client FR AVANT l'envoi (le serveur re-vérifie de toute façon).
// Les étoiles remplies sont en #EF9B0D ; Oui = vert #2D6A4F, Non = rouge #B01A19.
export default class extends Controller {
  static targets = ["star", "ratingInput", "recommendInput", "recommendYes", "recommendNo", "error"]
  static values = { ratingError: String, recommendError: String }

  setRating(event) {
    const value = parseInt(event.currentTarget.dataset.value, 10)
    this.ratingInputTarget.value = value
    this.starTargets.forEach((star) => {
      const on = parseInt(star.dataset.value, 10) <= value
      const svg = star.querySelector("svg")
      if (svg) svg.setAttribute("fill", on ? "#EF9B0D" : "none")
    })
    this.clearError()
  }

  setRecommend(event) {
    const value = event.currentTarget.dataset.value
    this.recommendInputTarget.value = value
    this.paintRecommend(value)
    this.clearError()
  }

  paintRecommend(value) {
    const yes = value === "1"
    this.style(this.recommendYesTarget, yes, "#2D6A4F")
    this.style(this.recommendNoTarget, !yes, "#B01A19")
  }

  style(button, active, color) {
    if (active) {
      button.style.background = `${color}15`
      button.style.borderColor = color
      button.style.color = color
    } else {
      button.style.background = ""
      button.style.borderColor = ""
      button.style.color = ""
    }
  }

  validate(event) {
    if (!this.ratingInputTarget.value) {
      this.fail(event, this.ratingErrorValue)
    } else if (!this.recommendInputTarget.value) {
      this.fail(event, this.recommendErrorValue)
    }
  }

  fail(event, message) {
    event.preventDefault()
    if (this.hasErrorTarget) {
      this.errorTarget.textContent = message
      this.errorTarget.classList.remove("hidden")
    }
  }

  clearError() {
    if (this.hasErrorTarget) this.errorTarget.classList.add("hidden")
  }
}
