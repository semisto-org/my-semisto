import { Controller } from "@hotwired/stimulus"

// #390 — recherche de contact (typeahead) avec création à la volée, par-dessus le
// <select> existant. AMÉLIORATION PROGRESSIVE : le select reste dans le DOM et
// reste la source de vérité soumise avec le formulaire ; sans JS, ce contrôleur ne
// se connecte pas et le select fonctionne tel quel.
//
// Cibles : select (le <select> d'origine), input (champ de recherche),
//          results (liste), panel (conteneur enrichi).
// Valeurs : searchUrl, createUrl, minLength, createLabel, emptyLabel.
export default class extends Controller {
  static targets = ["select", "input", "results", "panel"]
  static values = {
    searchUrl: String,
    createUrl: String,
    minLength: { type: Number, default: 2 },
    createLabel: String,
    emptyLabel: String,
  }

  connect() {
    // Le select ne disparaît du flux qu'une fois le JS actif (cf. no-JS ci-dessus).
    this.selectTarget.classList.add("hidden")
    this.panelTarget.classList.remove("hidden")
    this.reflectSelection()
    this.abortController = null
    // Un formulaire remis à zéro (Échap d'une cellule en ligne) remet le select à
    // sa valeur d'origine : le champ de recherche suit, une fois le reset passé.
    this.form = this.element.closest("form")
    this.onReset = () => setTimeout(() => { this.clearResults(); this.reflectSelection() })
    this.form?.addEventListener("reset", this.onReset)
  }

  disconnect() {
    this.abortController?.abort()
    this.form?.removeEventListener("reset", this.onReset)
  }

  // Entrée choisit le premier résultat proposé plutôt que de soumettre le
  // formulaire (ou d'enregistrer la cellule en ligne) avec l'ancien contact.
  clavier(event) {
    if (event.key !== "Enter") return
    const premier = this.resultsTarget.classList.contains("hidden") ? null : this.resultsTarget.querySelector("button")
    if (!premier) return
    event.preventDefault()
    event.stopPropagation()
    premier.click()
  }

  // Libellé courant du select → champ de recherche, pour que l'édition d'une pièce
  // déjà rattachée affiche le contact au lieu d'un champ vide.
  reflectSelection() {
    const option = this.selectTarget.selectedOptions[0]
    this.inputTarget.value = option && this.selectTarget.value ? option.text.trim() : ""
  }

  search() {
    const query = this.inputTarget.value.trim()
    // Vider la recherche détache le contact : sinon on garderait un id fantôme.
    if (query === "") this.selectTarget.value = ""
    if (query.length < this.minLengthValue) return this.clearResults()

    clearTimeout(this.debounce)
    this.debounce = setTimeout(() => this.fetchResults(query), 200)
  }

  async fetchResults(query) {
    this.abortController?.abort()
    this.abortController = new AbortController()
    try {
      const response = await fetch(`${this.searchUrlValue}?q=${encodeURIComponent(query)}`, {
        headers: { Accept: "application/json" },
        signal: this.abortController.signal,
      })
      if (!response.ok) return this.clearResults()
      const { contacts } = await response.json()
      this.render(contacts, query)
    } catch (error) {
      if (error.name !== "AbortError") this.clearResults()
    }
  }

  render(contacts, query) {
    this.resultsTarget.innerHTML = ""
    contacts.forEach((contact) => {
      this.resultsTarget.appendChild(this.option(contact.label, () => this.pick(contact)))
    })

    // #1174 — « aucun résultat » se DIT. Un panneau qui s'ouvre vide se lit comme
    // une recherche qui n'a pas encore répondu, et on attend pour rien.
    if (contacts.length === 0 && this.emptyLabelValue !== "") {
      this.resultsTarget.appendChild(this.note(this.emptyLabelValue))
    }

    // Rien qui corresponde exactement → proposer la création à la volée. Le
    // porteur d'un projet, lui, se CHOISIT et ne se crée pas ici (Contacto est la
    // seule porte d'entrée d'une personne) : sans URL de création, pas d'option.
    const exact = contacts.some((c) => c.label.toLowerCase() === query.toLowerCase())
    if (!exact && this.createUrlValue !== "") {
      const label = this.createLabelValue.replace("%{query}", query)
      const node = this.option(label, () => this.create(query))
      node.dataset.testid = "contact-picker-create"
      this.resultsTarget.appendChild(node)
    }
    this.resultsTarget.classList.remove("hidden")
  }

  // Une ligne non cliquable (message), pour ne pas faire passer une explication
  // pour un choix.
  note(label) {
    const span = document.createElement("span")
    span.textContent = label
    span.className = "block px-3 py-1.5 text-left text-sm text-loam-400"
    span.dataset.testid = "contact-picker-empty"
    return span
  }

  option(label, onPick) {
    const button = document.createElement("button")
    // type=button OBLIGATOIRE : sans lui, un <button> dans un <form> est un submit
    // — le clic soumettait le formulaire et avortait le fetch de création à la volée.
    button.type = "button"
    button.textContent = label
    button.className =
      "block w-full truncate px-3 py-1.5 text-left text-sm text-loam-700 transition hover:bg-loam-50"
    button.dataset.testid = "contact-picker-option"
    // Le focus reste dans le champ : une cellule en ligne qui le perdrait se
    // refermerait (focusout) avant que le clic n'arrive (Safari ne focalise pas
    // un bouton cliqué).
    button.addEventListener("mousedown", (event) => event.preventDefault())
    button.addEventListener("click", onPick)
    return button
  }

  pick(contact) {
    this.ensureOption(contact)
    this.selectTarget.value = String(contact.id)
    this.inputTarget.value = contact.label
    this.clearResults()
    // Le formulaire autour peut réagir au choix (ex. résumé du client d'une facture).
    this.selectTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }

  // Le contact trouvé/créé peut ne pas être dans les <option> rendues au chargement :
  // on l'ajoute pour que le select porte bien la valeur soumise.
  ensureOption(contact) {
    const existing = this.selectTarget.querySelector(`option[value="${contact.id}"]`)
    if (existing) return
    const option = document.createElement("option")
    option.value = String(contact.id)
    option.text = contact.label
    this.selectTarget.appendChild(option)
  }

  async create(label) {
    const token = document.querySelector('meta[name="csrf-token"]')?.content
    const response = await fetch(this.createUrlValue, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        "X-CSRF-Token": token,
      },
      body: JSON.stringify({ label }),
    })
    if (!response.ok) return this.clearResults()
    const { contact } = await response.json()
    this.pick(contact)
  }

  clearResults() {
    this.resultsTarget.innerHTML = ""
    this.resultsTarget.classList.add("hidden")
  }
}
