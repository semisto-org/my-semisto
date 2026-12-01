import { Controller } from "@hotwired/stimulus"

// ISC-221 — suggestions du catalogue botanique pendant la saisie d'une palette.
// Un <datalist> natif plutôt qu'une liste maison : le navigateur gère le clavier,
// l'accessibilité et le rendu mobile, et le champ reste utilisable si le JS ne
// charge pas — la saisie libre doit rester possible (un designer note souvent une
// espèce avant qu'elle n'existe au catalogue).
export default class extends Controller {
  static targets = ["input", "list"]
  static values = { url: String }

  connect() { this.timer = null }
  disconnect() { clearTimeout(this.timer) }

  // Débounce : la frappe d'un nom latin produit sinon une requête par lettre.
  suggest() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.fetchSuggestions(), 200)
  }

  async fetchSuggestions() {
    const query = this.inputTarget.value.trim()
    if (query.length < 2) return this.render([])

    try {
      const response = await fetch(`${this.urlValue}?q=${encodeURIComponent(query)}`, {
        headers: { Accept: "application/json" }
      })
      if (!response.ok) return
      this.render(await response.json())
    } catch {
      // Réseau indisponible : on laisse le champ en saisie libre, sans bruit.
    }
  }

  render(varieties) {
    this.listTarget.innerHTML = ""
    for (const variety of varieties) {
      const option = document.createElement("option")
      option.value = variety.latin_name
      if (variety.common_names_fr) option.label = variety.common_names_fr
      this.listTarget.appendChild(option)
    }
  }
}
