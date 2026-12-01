import { Controller } from "@hotwired/stimulus"

// Basecamp-5 style "jump menu": click the centered wordmark to open a panel
// with global destinations, search, and recent projects. Esc / outside-click
// close it; the search field is focused on open. Turbo-friendly (uses the
// native `hidden` attribute, re-binds on connect after Drive navigations).
//
// Mouvement (docs/design-motion.md partie II, classe .tn-menu de
// motion/menus.css) : le panneau grandit depuis le centre de son déclencheur
// (data-origin="top-center" posé dans la vue). Même patron que overflow-menu —
// reflow forcé entre le retrait de `hidden` et la pose de `.is-open`, sinon le
// navigateur saute l'état de départ et rien ne transitionne.
export default class extends Controller {
  static targets = ["panel", "search", "trigger"]

  connect() {
    this._onDocClick = this.closeOnOutside.bind(this)
    this._onKey = this.closeOnEsc.bind(this)
    this._closeTimeout = null
    // Cmd/Ctrl+J (dispatched by keyboard_controller) opens this menu (ISC-173).
    // Refonte, étape 5 : un écran entré dans le cadre porte deux exemplaires du
    // menu (l'en-tête, replié sur grand écran, et la barre latérale, absente
    // sur téléphone). Seul celui qu'on voit répond au raccourci.
    this._onGlobalOpen = () => { if (this.element.getClientRects().length > 0) this.open() }
    document.addEventListener("jump-menu:open", this._onGlobalOpen)
    // 2026-10-28 (Michael : « le panneau de recherche doit se fermer au clic
    // ailleurs ou à Échap ») — Turbo photographiait la page AVEC le panneau
    // ouvert : au retour arrière, il revenait ouvert, sans les écoutes du clic
    // extérieur et d'Échap, posées par `open()`, et rien ne le refermait. Il
    // est désormais fermé avant la photo, et une page qui revient avec un
    // panneau ouvert le referme en se connectant.
    this._onBeforeCache = () => this.closeNow()
    document.addEventListener("turbo:before-cache", this._onBeforeCache)
    if (this.isOpen) this.closeNow()
  }

  disconnect() {
    document.removeEventListener("click", this._onDocClick)
    document.removeEventListener("keydown", this._onKey)
    document.removeEventListener("jump-menu:open", this._onGlobalOpen)
    document.removeEventListener("turbo:before-cache", this._onBeforeCache)
    if (this._closeTimeout) clearTimeout(this._closeTimeout)
  }

  toggle(event) {
    event.preventDefault()
    this.isOpen ? this.close() : this.open()
  }

  open() {
    if (this._closeTimeout) clearTimeout(this._closeTimeout)
    this.panelTarget.hidden = false
    this.showInTopLayer()
    this.panelTarget.classList.remove("is-closing")
    void this.panelTarget.offsetWidth
    this.panelTarget.classList.add("is-open")
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "true")
    document.addEventListener("click", this._onDocClick)
    document.addEventListener("keydown", this._onKey)
    if (this.hasSearchTarget) requestAnimationFrame(() => this.searchTarget.focus())
  }

  close() {
    if (this.panelTarget.hidden) return
    this.panelTarget.classList.remove("is-open")
    this.panelTarget.classList.add("is-closing")
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "false")
    document.removeEventListener("click", this._onDocClick)
    document.removeEventListener("keydown", this._onKey)
    const closeMs = parseFloat(getComputedStyle(this.panelTarget).transitionDuration) * 1000 || 0
    this._closeTimeout = setTimeout(() => {
      this.panelTarget.classList.remove("is-closing")
      this.hideFromTopLayer()
      this.panelTarget.hidden = true
    }, closeMs)
  }

  // Sans transition : avant la photo de Turbo, ou à la reconnexion.
  closeNow() {
    if (this._closeTimeout) clearTimeout(this._closeTimeout)
    this.panelTarget.classList.remove("is-open", "is-closing")
    this.hideFromTopLayer()
    this.panelTarget.hidden = true
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "false")
    document.removeEventListener("click", this._onDocClick)
    document.removeEventListener("keydown", this._onKey)
  }

  get isOpen() {
    return !this.panelTarget.hidden
  }

  // 2026-10-28 (Michael) — le voile flou derrière le panneau : le panneau
  // est un <dialog>, ouvert en modal dans la couche supérieure ; son
  // ::backdrop floute toute la page (motion/menus.css, `.tn-recherche`) et
  // la page dessous devient inerte. Échap déclenche `cancel` : on prend la
  // main pour fermer avec la transition (closeOnEsc).
  showInTopLayer() {
    const panel = this.panelTarget
    if (typeof panel.showModal !== "function" || panel.open) return
    panel.showModal()
  }

  hideFromTopLayer() {
    const panel = this.panelTarget
    if (typeof panel.close !== "function" || !panel.open) return
    panel.close()
  }

  closeOnOutside(event) {
    if (!this.element.contains(event.target)) return this.close()
    // Un clic sur le voile (::backdrop) a pour cible le dialog lui-même :
    // on le reconnaît à sa position, hors du rectangle du panneau.
    if (event.target === this.panelTarget && !this.pointInPanel(event)) this.close()
  }

  pointInPanel({ clientX: x, clientY: y }) {
    const r = this.panelTarget.getBoundingClientRect()
    return x >= r.left && x <= r.right && y >= r.top && y <= r.bottom
  }

  // Le `cancel` natif du dialog (Échap, geste « retour » d'Android) fermerait
  // sans transition et sans nettoyer nos écoutes.
  cancel(event) {
    event.preventDefault()
    this.close()
  }

  closeOnEsc(event) {
    if (event.key !== "Escape") return
    event.preventDefault()
    this.close()
  }
}
