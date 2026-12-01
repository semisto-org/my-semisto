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
// bulle devient un panneau collé en bas (`data-sheet`, CSS `.tn-cal-bulle`).
export default class extends Controller {
  static targets = [ "panel", "template" ]
  static MARGE = 8
  static ECART = 8
  static MOBILE = 768

  connect() {
    this.dehors = (event) => {
      if (this.panelTarget.hidden) return
      if (this.panelTarget.contains(event.target)) return
      // Un clic sur un AUTRE déclencheur rouvre la bulle sur lui : c'est son
      // action qui s'en charge, on ne ferme pas ici pour ne pas clignoter.
      if (event.target.closest?.("[data-calendar-bubble-id-param]")) return
      this.close()
    }
    this.echap = (event) => {
      if (event.key === "Escape" && !this.panelTarget.hidden) {
        event.preventDefault()
        this.close()
      }
    }
    this.reposer = () => { if (!this.panelTarget.hidden) this.#placer() }
    document.addEventListener("click", this.dehors, true)
    document.addEventListener("keydown", this.echap)
    window.addEventListener("resize", this.reposer)
    // En capture : le défilement d'un ANCÊTRE déplace le déclencheur, et un
    // panneau `fixed` resterait planté en l'air.
    document.addEventListener("scroll", this.reposer, true)
  }

  disconnect() {
    document.removeEventListener("click", this.dehors, true)
    document.removeEventListener("keydown", this.echap)
    window.removeEventListener("resize", this.reposer)
    document.removeEventListener("scroll", this.reposer, true)
  }

  open(event) {
    // Ctrl/Cmd-clic, clic du milieu : l'intention est d'ouvrir la PAGE dans
    // un onglet. On laisse le lien faire son travail.
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.button === 1) return
    const id = String(event.params.id)
    const modele = this.templateTargets.find((t) => t.dataset.bubbleId === id)
    if (!modele) return // pas de fiche : le lien navigue, comme sans JS

    event.preventDefault()
    event.stopPropagation()
    this.declencheur = event.currentTarget
    this.panelTarget.replaceChildren(modele.content.cloneNode(true))
    this.panelTarget.dataset.bubbleId = id
    this.panelTarget.hidden = false
    this.#placer()
    const cible = this.panelTarget.querySelector("[data-calendar-bubble-focus]") || this.panelTarget
    cible.focus({ preventScroll: true })
  }

  close() {
    if (this.panelTarget.hidden) return
    this.panelTarget.hidden = true
    this.panelTarget.replaceChildren()
    delete this.panelTarget.dataset.bubbleId
    // Le focus revient à l'élément qui a ouvert la bulle : sinon Échap
    // laisserait le clavier nulle part.
    if (this.declencheur?.isConnected) this.declencheur.focus({ preventScroll: true })
    this.declencheur = null
  }

  #placer() {
    const panneau = this.panelTarget
    const vue = { largeur: document.documentElement.clientWidth, hauteur: window.innerHeight }
    for (const p of [ "left", "top", "right", "bottom" ]) panneau.style[p] = ""

    if (vue.largeur < this.constructor.MOBILE) {
      panneau.dataset.sheet = ""
      return
    }
    delete panneau.dataset.sheet
    if (!this.declencheur) return

    const { MARGE, ECART } = this.constructor
    const r = this.declencheur.getBoundingClientRect()
    const largeur = panneau.offsetWidth
    const hauteur = Math.min(panneau.offsetHeight, vue.hauteur - 2 * MARGE)
    const bornerX = (x) => Math.min(Math.max(x, MARGE), vue.largeur - MARGE - largeur)
    const bornerY = (y) => Math.min(Math.max(y, MARGE), vue.hauteur - MARGE - hauteur)

    let gauche, haut
    if (r.right + ECART + largeur <= vue.largeur - MARGE) {
      gauche = r.right + ECART                       // à droite
      haut = bornerY(r.top)
    } else if (r.left - ECART - largeur >= MARGE) {
      gauche = r.left - ECART - largeur              // à gauche
      haut = bornerY(r.top)
    } else {
      gauche = bornerX(r.left)                       // dessous, sinon dessus
      haut = r.bottom + ECART + hauteur <= vue.hauteur - MARGE ? r.bottom + ECART : bornerY(r.top - ECART - hauteur)
    }
    panneau.style.left = `${Math.round(gauche)}px`
    panneau.style.top = `${Math.round(haut)}px`
  }
}
