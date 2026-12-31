import { Controller } from "@hotwired/stimulus"

// Listing clients annuel (audit comptable, priorité 5) — LE N° DE TVA SE
// CONTRÔLE PENDANT LA FRAPPE.
//
// Même calcul que `VatNumber` (app/models/vat_number.rb) : on range le numéro
// (« be 0790.631.657 » → « BE0790631657 », le seul numéro d'entreprise reçoit
// son « BE »), puis un numéro belge doit avoir dix chiffres commençant par 0 ou
// 1 et une clé modulo 97 juste ; un numéro étranger se contrôle sur la forme.
//
// LA GARDE RESTE AU MODÈLE. Ce contrôleur dit l'erreur sous le champ et pose
// `setCustomValidity`, si bien que le navigateur refuse l'envoi d'un numéro
// faux ; le serveur, lui, refait le contrôle et ne croit que lui-même.
export default class extends Controller {
  static targets = ["field", "output"]
  static values = { invalidBe: String, invalidCheck: String, invalidForm: String, ok: String }

  connect() {
    this.check()
  }

  check() {
    const number = this.constructor.normalize(this.fieldTarget.value)
    const error = number ? this.error(number) : null
    this.fieldTarget.setCustomValidity(error || "")
    this.fieldTarget.setAttribute("aria-invalid", error ? "true" : "false")
    if (!this.hasOutputTarget) return

    this.outputTarget.textContent = error || (number ? this.okValue.replace("%{numero}", number) : "")
    this.outputTarget.classList.toggle("text-danger-600", !!error)
    this.outputTarget.classList.toggle("text-lichen-700", !error)
  }

  // À la sortie du champ, le numéro s'affiche rangé.
  tidy() {
    const number = this.constructor.normalize(this.fieldTarget.value)
    if (number && !this.error(number)) this.fieldTarget.value = number
    this.check()
  }

  error(number) {
    if (number.startsWith("BE")) {
      if (!/^BE[01]\d{9}$/.test(number)) return this.invalidBeValue
      const digits = number.slice(2)
      return 97 - (Number(digits.slice(0, 8)) % 97) === Number(digits.slice(8)) ? null : this.invalidCheckValue
    }
    return /^[A-Z]{2}[0-9A-Z]{2,13}$/.test(number) ? null : this.invalidFormValue
  }

  static normalize(value) {
    let flat = (value || "").toUpperCase().replace(/[^A-Z0-9]/g, "")
    if (!flat) return null
    if (/^\d{9,10}$/.test(flat)) flat = `BE${flat}`
    if (/^BE\d{9}$/.test(flat)) flat = `BE0${flat.slice(2)}`
    return flat
  }
}
