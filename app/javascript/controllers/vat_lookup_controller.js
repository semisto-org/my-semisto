import { Controller } from "@hotwired/stimulus"

// 2026-10-28 — LE N° DE TVA REMPLIT LA FICHE (Michael : « comme Billit et
// OkiOki »). Dès qu'un numéro valable est tapé, on demande au serveur
// (`VatLookup` : VIES pour le nom et l'adresse du siège, Recommand pour Peppol)
// et on remplit les champs ENCORE VIDES. Rien de ce qui est déjà saisi n'est
// écrasé ; si le registre dit autre chose, un bouton propose de le reprendre.
//
// Au chargement d'une fiche qui a déjà un numéro, on ne remplit rien : on dit
// seulement ce que le registre sait (et si l'entreprise est sur Peppol).
//
// Cibles : vat (le champ, contrôlé par `numero-tva` qui pose sa validité),
// name, street, postalCode, city, country, kind (select personne/organisation,
// facultatif), status (la ligne d'état sous le numéro).
export default class extends Controller {
  static targets = ["vat", "name", "street", "postalCode", "city", "country", "kind", "status"]
  static values = { url: String, labels: Object }

  connect() {
    this.lastQuery = null
    if (this.currentNumber()) this.lookup({ fill: false })
  }

  disconnect() {
    clearTimeout(this.debounce)
    this.abortController?.abort()
  }

  // Sur la frappe : on attend que le numéro soit complet et valable.
  queue() {
    clearTimeout(this.debounce)
    this.debounce = setTimeout(() => this.lookup({ fill: true }), 400)
  }

  currentNumber() {
    if (!this.hasVatTarget) return null
    const value = this.vatTarget.value.trim()
    if (!value || !this.vatTarget.validity.valid) return null
    return value.toUpperCase().replace(/[^A-Z0-9]/g, "")
  }

  async lookup({ fill }) {
    const number = this.currentNumber()
    if (!number) {
      this.lastQuery = null
      return this.clearStatus()
    }
    if (number === this.lastQuery) return
    this.lastQuery = number

    this.abortController?.abort()
    this.abortController = new AbortController()
    this.renderStatus([{ text: this.labelsValue.searching, muted: true }])
    try {
      const response = await fetch(`${this.urlValue}?vat=${encodeURIComponent(number)}`, {
        headers: { Accept: "application/json" },
        signal: this.abortController.signal,
      })
      if (!response.ok) return this.clearStatus()
      this.show(await response.json(), fill)
    } catch (error) {
      if (error.name !== "AbortError") this.clearStatus()
    }
  }

  show(data, fill) {
    this.result = data // `this.data` est réservé par Stimulus
    const parts = []
    if (data.found === true) {
      const filled = fill ? this.fill({ overwrite: false }) : []
      parts.push({ text: this.labelsValue.found.replace("%{name}", data.name || data.vat_number) })
      if (filled.length) parts.push({ text: this.labelsValue.filled, muted: true })
      if (this.differs()) parts.push({ action: this.labelsValue.apply })
    } else if (data.found === false) {
      parts.push({ text: this.labelsValue.not_found, warn: true })
    } else {
      parts.push({ text: this.labelsValue.unavailable, muted: true })
    }
    if (data.peppol === true) parts.push({ badge: this.labelsValue.peppol_yes, ok: true, title: data.peppol_address })
    if (data.peppol === false) parts.push({ badge: this.labelsValue.peppol_no })
    this.renderStatus(parts)
  }

  // Le bouton « Reprendre les données du registre » : écrase cette fois.
  apply() {
    if (!this.result) return
    this.fill({ overwrite: true })
    this.show(this.result, false)
  }

  // Les paires (champ, valeur du registre) que cette fiche peut recevoir.
  pairs() {
    const d = this.result || {}
    const pairs = [
      [this.hasStreetTarget && this.streetTarget, d.street],
      [this.hasPostalCodeTarget && this.postalCodeTarget, d.postal_code],
      [this.hasCityTarget && this.cityTarget, d.city],
      [this.hasCountryTarget && this.countryTarget, d.country],
    ]
    // Le nom d'entreprise ne va qu'à une organisation.
    const organisation = !this.hasKindTarget || this.kindTarget.value === "organisation"
    if (organisation) pairs.unshift([this.hasNameTarget && this.nameTarget, d.name])
    return pairs.filter(([field, value]) => field && value)
  }

  fill({ overwrite }) {
    const filled = []
    this.pairs().forEach(([field, value]) => {
      if (!overwrite && field.value.trim() !== "") return
      if (field.value === value) return
      field.value = value
      field.dispatchEvent(new Event("input", { bubbles: true }))
      filled.push(field)
    })
    return filled
  }

  differs() {
    const flat = (s) => (s || "").toLowerCase().replace(/[^a-z0-9]/g, "")
    return this.pairs().some(([field, value]) => field.value.trim() !== "" && flat(field.value) !== flat(value))
  }

  clearStatus() {
    if (this.hasStatusTarget) this.statusTarget.replaceChildren()
  }

  renderStatus(parts) {
    if (!this.hasStatusTarget) return
    const nodes = parts.map((part) => {
      if (part.action) {
        const button = document.createElement("button")
        button.type = "button" // sans quoi le clic soumettrait le formulaire
        button.textContent = part.action
        button.className = "cursor-pointer font-semibold text-adm-ink underline decoration-dotted underline-offset-2 hover:text-adm"
        button.dataset.action = "vat-lookup#apply"
        button.dataset.testid = "vat-lookup-apply"
        return button
      }
      const span = document.createElement("span")
      span.textContent = part.text || part.badge
      if (part.badge) {
        span.className = part.ok
          ? "inline-flex items-center rounded-full bg-lichen-100 px-2 py-0.5 font-semibold text-lichen-800"
          : "inline-flex items-center rounded-full bg-loam-100 px-2 py-0.5 font-semibold text-loam-600"
        span.dataset.testid = part.ok ? "vat-lookup-peppol-yes" : "vat-lookup-peppol-no"
        if (part.title) span.title = part.title
      } else {
        span.className = part.warn ? "text-danger-600" : part.muted ? "text-loam-400" : "text-loam-700"
      }
      return span
    })
    this.statusTarget.replaceChildren(...nodes)
  }
}
