import { Controller } from "@hotwired/stimulus"

// ISC-65 — sélecteur d'emoji du composer (pings ET chat : c'est le même composer,
// art. 1074 §5.3 / 1052). Palette courte et locale plutôt qu'une librairie
// distante : un import CDN dans le bootstrap JS casse tout Stimulus s'il est
// bloqué (cf. PR #328), et les claviers système offrent déjà le catalogue complet.
// Ce sélecteur sert la frappe rapide, pas l'exhaustivité.
//
// Mouvement (docs/design-motion.md partie II, classe .tn-menu de
// motion/menus.css) : le panneau grandit depuis son coin d'ancrage (le
// partial pose data-origin="bottom-right", le panneau s'ouvrant AU-DESSUS du
// bouton ☺). Même patron reflow + is-open/is-closing que overflow-menu et
// jump-menu — mais `close` reste réservé à l'action « clic extérieur »
// (bindée par le composer appelant), donc l'animation de fermeture vit dans
// #animateClose, appelée par les trois points d'entrée (insert, close, Échap).
export default class extends Controller {
  static targets = ["panel", "field"]

  connect() {
    this._closeTimeout = null
  }

  disconnect() {
    if (this._closeTimeout) clearTimeout(this._closeTimeout)
  }

  toggle(event) {
    event.preventDefault()
    this.panelTarget.hidden ? this.open() : this.#animateClose()
  }

  open() {
    if (this._closeTimeout) clearTimeout(this._closeTimeout)
    this.panelTarget.hidden = false
    this.panelTarget.classList.remove("is-closing")
    void this.panelTarget.offsetWidth
    this.panelTarget.classList.add("is-open")
  }

  #animateClose() {
    if (this.panelTarget.hidden) return
    this.panelTarget.classList.remove("is-open")
    this.panelTarget.classList.add("is-closing")
    const closeMs = parseFloat(getComputedStyle(this.panelTarget).transitionDuration) * 1000 || 0
    this._closeTimeout = setTimeout(() => {
      this.panelTarget.classList.remove("is-closing")
      this.panelTarget.hidden = true
    }, closeMs)
  }

  // Insère à la position du curseur — coller un emoji ne doit pas écraser ce qui
  // est déjà tapé ni forcer un retour en fin de champ.
  //
  // #597 — le composer du chat est devenu un `<lexxy-editor>` ; les pings gardent
  // leur zone de texte. Deux champs, deux façons d'insérer, et c'est le champ qui
  // décide : un éditeur riche n'a ni `selectionStart` ni `value` de chaîne.
  insert(event) {
    event.preventDefault()
    const emoji = event.currentTarget.dataset.emoji
    const field = this.fieldTarget

    if (field.tagName === "LEXXY-EDITOR") {
      this.#insertInRichEditor(field, emoji)
    } else {
      const start = field.selectionStart ?? field.value.length
      const end = field.selectionEnd ?? field.value.length

      field.value = field.value.slice(0, start) + emoji + field.value.slice(end)
      field.selectionStart = field.selectionEnd = start + emoji.length
      field.focus()
    }

    this.#animateClose()
  }

  // On TAPE l'emoji plutôt que de réécrire le document : `insertText` passe par
  // `beforeinput`, l'événement que Lexical écoute pour tenir son état, son
  // historique et sa sélection. Reconstruire `value` à la main insérerait bien le
  // caractère, mais annulerait l'historique et replacerait le curseur au début —
  // et « annuler » ne saurait plus revenir en arrière.
  #insertInRichEditor(field, emoji) {
    field.focus()
    document.execCommand("insertText", false, emoji)
  }

  // Fermer au clic extérieur et à Échap, comme les autres surfaces dépliantes.
  close(event) {
    if (this.element.contains(event.target)) return
    this.#animateClose()
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.#animateClose()
  }
}
