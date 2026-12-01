import { Controller } from "@hotwired/stimulus"

// P.2 — Catalogue Pépinière : recherche texte (accélérateur) + chips dispo
// (secondaire) en filtrage CLIENT, comme l'annuaire. Le serveur rend tout ;
// ce contrôleur ne fait que masquer. Une carte est visible si elle matche à la
// fois la requête ET le filtre de statut actif ; une section sans carte visible
// se masque.
export default class extends Controller {
  static targets = ["query", "chip", "card", "section", "noResults"]

  connect() {
    this.status = "all"
    this.apply()
  }

  filter() { this.apply() }

  setFilter(event) {
    this.status = event.currentTarget.dataset.status || "all"
    this.chipTargets.forEach((chip) => {
      const active = chip === event.currentTarget
      chip.classList.toggle("is-active", active)
      chip.setAttribute("aria-pressed", String(active))
    })
    this.apply()
  }

  apply() {
    const q = (this.hasQueryTarget ? this.queryTarget.value : "").trim().toLowerCase()
    let visible = 0

    this.cardTargets.forEach((card) => {
      const matchText = q === "" || (card.dataset.nurseryName || "").includes(q)
      const matchStatus = this.status === "all" || card.dataset.nurseryStatus === this.status
      const show = matchText && matchStatus
      card.classList.toggle("hidden", !show)
      if (show) visible++
    })

    this.sectionTargets.forEach((section) => {
      const any = section.querySelector("[data-nursery-target='card']:not(.hidden)")
      section.classList.toggle("hidden", !any)
    })

    if (this.hasNoResultsTarget) {
      this.noResultsTarget.classList.toggle("hidden", visible !== 0)
    }
  }
}
