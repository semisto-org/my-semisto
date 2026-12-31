import { Controller } from "@hotwired/stimulus"

// #1379 (ISC-1465) — LA BULLE DE DÉTAIL DU CALENDRIER DU HUB.
//
// Michael, 2026-09-22 : « ouvrir un événement fait perdre la grille ». Le
// détail était une modale plein écran ; il devient une bulle ANCRÉE à ce qu'on
// a cliqué — puce, bandeau, ligne d'agenda ou entrée « À venir » — SANS
// navigation. Un seul bouton, « Ouvrir », mène à la page de l'événement.
//
// POURQUOI UN CONTRÔLEUR DÉDIÉ et pas `popover_controller` : celui-ci porte le
// comportement d'UN `<details>` et de SON panneau. Ici, quarante déclencheurs
// partagent UN panneau, et chacun doit y verser un contenu différent — ce que
// le `<details>` ne sait pas faire sans dupliquer quarante panneaux dans la
// page. On reprend ses gestes (clic extérieur, Échap, focus rendu, marge de
// sécurité de 8 px) sans ses hypothèses.
//
// LE CONTENU est rendu par le serveur, une fois par événement, dans un
// `<template data-bubble-id>` (`calendar/_bubble`) : aucune requête au clic,
// aucune donnée recalculée en JavaScript.
//
// SANS JAVASCRIPT, chaque déclencheur reste un vrai lien vers la page de
// l'événement : l'action n'existe pas, le clic navigue.
//
// POSITION : à droite de l'élément, sinon à gauche, sinon dessous (ou dessus
// s'il n'y a pas la place dessous) — jamais hors de l'écran. Sous 768 px, la
// bulle devient un panneau collé en bas (`data-sheet`, CSS `.tn-cal-bubble`).
export default class extends Controller {
  static targets = [ "panel", "template" ]
  static EDGE_MARGIN = 8
  static GAP = 8
  static MOBILE = 768

  connect() {
    this.outside = (event) => {
      if (this.panelTarget.hidden) return
      if (this.panelTarget.contains(event.target)) return
      // Un clic sur un AUTRE déclencheur rouvre la bulle sur lui : c'est son
      // action qui s'en charge, on ne ferme pas ici pour ne pas clignoter.
      if (event.target.closest?.("[data-calendar-bubble-id-param]")) return
      this.close()
    }
    this.escape = (event) => {
      if (event.key === "Escape" && !this.panelTarget.hidden) {
        event.preventDefault()
        this.close()
      }
    }
    this.putBack = () => { if (!this.panelTarget.hidden) this.#place() }
    document.addEventListener("click", this.outside, true)
    document.addEventListener("keydown", this.escape)
    window.addEventListener("resize", this.putBack)
    // En capture : le défilement d'un ANCÊTRE déplace le déclencheur, et un
    // panneau `fixed` resterait planté en l'air.
    document.addEventListener("scroll", this.putBack, true)
  }

  disconnect() {
    document.removeEventListener("click", this.outside, true)
    document.removeEventListener("keydown", this.escape)
    window.removeEventListener("resize", this.putBack)
    document.removeEventListener("scroll", this.putBack, true)
  }

  open(event) {
    // Ctrl/Cmd-clic, clic du milieu : l'intention est d'ouvrir la PAGE dans
    // un onglet. On laisse le lien faire son travail.
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.button === 1) return
    const id = String(event.params.id)
    const template = this.templateTargets.find((t) => t.dataset.bubbleId === id)
    if (!template) return // pas de fiche : le lien navigue, comme sans JS

    event.preventDefault()
    event.stopPropagation()
    this.trigger = event.currentTarget
    this.panelTarget.replaceChildren(template.content.cloneNode(true))
    this.panelTarget.dataset.bubbleId = id
    this.panelTarget.hidden = false
    this.#place()
    const target = this.panelTarget.querySelector("[data-calendar-bubble-focus]") || this.panelTarget
    target.focus({ preventScroll: true })
  }

  close() {
    if (this.panelTarget.hidden) return
    this.panelTarget.hidden = true
    this.panelTarget.replaceChildren()
    delete this.panelTarget.dataset.bubbleId
    // Le focus revient à l'élément qui a ouvert la bulle : sinon Échap
    // laisserait le clavier nulle part.
    if (this.trigger?.isConnected) this.trigger.focus({ preventScroll: true })
    this.trigger = null
  }

  #place() {
    const panel = this.panelTarget
    const viewportBox = { width: document.documentElement.clientWidth, height: window.innerHeight }
    for (const p of [ "left", "top", "right", "bottom" ]) panel.style[p] = ""

    if (viewportBox.width < this.constructor.MOBILE) {
      panel.dataset.sheet = ""
      return
    }
    delete panel.dataset.sheet
    if (!this.trigger) return

    const { EDGE_MARGIN, GAP } = this.constructor
    const r = this.trigger.getBoundingClientRect()
    const width = panel.offsetWidth
    const height = Math.min(panel.offsetHeight, viewportBox.height - 2 * EDGE_MARGIN)
    const clampX = (x) => Math.min(Math.max(x, EDGE_MARGIN), viewportBox.width - EDGE_MARGIN - width)
    const clampY = (y) => Math.min(Math.max(y, EDGE_MARGIN), viewportBox.height - EDGE_MARGIN - height)

    let left, top
    if (r.right + GAP + width <= viewportBox.width - EDGE_MARGIN) {
      left = r.right + GAP                       // à droite
      top = clampY(r.top)
    } else if (r.left - GAP - width >= EDGE_MARGIN) {
      left = r.left - GAP - width              // à gauche
      top = clampY(r.top)
    } else {
      left = clampX(r.left)                       // dessous, sinon dessus
      top = r.bottom + GAP + height <= viewportBox.height - EDGE_MARGIN ? r.bottom + GAP : clampY(r.top - GAP - height)
    }
    panel.style.left = `${Math.round(left)}px`
    panel.style.top = `${Math.round(top)}px`
  }
}
