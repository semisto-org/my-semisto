import { Controller } from "@hotwired/stimulus"

// Listing clients annuel (audit comptable, priorité 5) — LE N° DE TVA SE
// CONTRÔLE PENDANT LA FRAPPE.
//
// Même calcul que `NumeroTva` (app/models/numero_tva.rb) : on range le numéro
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
    const numero = this.constructor.normalize(this.fieldTarget.value)
    const erreur = numero ? this.erreur(numero) : null
    this.fieldTarget.setCustomValidity(erreur || "")
    this.fieldTarget.setAttribute("aria-invalid", erreur ? "true" : "false")
    if (!this.hasOutputTarget) return

    this.outputTarget.textContent = erreur || (numero ? this.okValue.replace("%{numero}", numero) : "")
    this.outputTarget.classList.toggle("text-danger-600", !!erreur)
    this.outputTarget.classList.toggle("text-lichen-700", !erreur)
  }

  // À la sortie du champ, le numéro s'affiche rangé.
  tidy() {
    const numero = this.constructor.normalize(this.fieldTarget.value)
    if (numero && !this.erreur(numero)) this.fieldTarget.value = numero
    this.check()
  }

  erreur(numero) {
    if (numero.startsWith("BE")) {
      if (!/^BE[01]\d{9}$/.test(numero)) return this.invalidBeValue
      const chiffres = numero.slice(2)
      return 97 - (Number(chiffres.slice(0, 8)) % 97) === Number(chiffres.slice(8)) ? null : this.invalidCheckValue
    }
    return /^[A-Z]{2}[0-9A-Z]{2,13}$/.test(numero) ? null : this.invalidFormValue
  }

  static normalize(value) {
    let flat = (value || "").toUpperCase().replace(/[^A-Z0-9]/g, "")
    if (!flat) return null
    if (/^\d{9,10}$/.test(flat)) flat = `BE${flat}`
    if (/^BE\d{9}$/.test(flat)) flat = `BE0${flat.slice(2)}`
    return flat
  }
}
