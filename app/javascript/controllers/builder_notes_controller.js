import { Controller } from "@hotwired/stimulus"
import { refuserDeVider, valeurDeLEditeur } from "autosave_guard"

// ISC-1152 (#1183) — LES NOTES INTERNES S'ENREGISTRENT QUAND ON PART DU CHAMP.
//
// Patron `MeetingNote`, avec UNE différence assumée : la note de réunion se
// sauve à la frappe (débat de 800 ms) parce qu'on écrit pendant que ça parle et
// qu'on peut fermer l'onglet à tout moment ; une note de triage s'écrit d'un
// trait, puis on clique ailleurs. Le `blur` suffit donc, et il évite d'envoyer
// quinze versions d'un paragraphe qu'on est encore en train de tourner.
//
// `focusout` et NON `blur` : le focus vit à l'intérieur du custom element Lexxy,
// et `blur` ne remonte pas jusqu'à la section — l'écouteur ne se serait jamais
// déclenché. `focusout` bouillonne, lui.
//
// Les trois gardes du module partagé (`autosave_guard.js`) s'appliquent mot pour
// mot : un éditeur non hydraté rend `null` et fait sortir ; une sauvegarde de
// fond n'écrit que du contenu ; tant que personne n'a tapé, un champ vide est un
// champ pas prêt — pas une note effacée.
export default class extends Controller {
  static values = { url: String, savedLabel: String }
  static targets = ["status", "error"]

  connect() {
    this.lastSent = null
    this.touched = false
    this.element.addEventListener("lexxy:change", this.onChange)
    this.flushOnLeave = () => this.save({ keepalive: true, background: true })
    window.addEventListener("beforeunload", this.flushOnLeave)
  }

  disconnect() {
    this.element.removeEventListener("lexxy:change", this.onChange)
    window.removeEventListener("beforeunload", this.flushOnLeave)
  }

  onChange = () => {
    this.touched = true
  }

  async save({ keepalive = false, background = false } = {}) {
    const value = valeurDeLEditeur(this.element)
    if (value === null) return
    if (value === this.lastSent) return
    if (refuserDeVider({ value, background, touched: this.touched })) return

    const body = new FormData()
    body.append("builder_request[builder_notes]", value)

    try {
      const response = await fetch(this.urlValue, {
        method: "PATCH",
        headers: {
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content,
          "Accept": "text/vnd.turbo-stream.html, text/html"
        },
        body,
        keepalive
      })
      if (!response.ok) throw new Error(response.status)
      this.lastSent = value
      if (this.hasStatusTarget && this.hasSavedLabelValue) this.statusTarget.textContent = this.savedLabelValue
      if (this.hasErrorTarget) this.errorTarget.hidden = true
    } catch {
      // La valeur reste ≠ lastSent : la prochaine sortie de champ retente.
      if (this.hasErrorTarget) this.errorTarget.hidden = false
    }
  }
}
