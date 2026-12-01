import { Controller } from "@hotwired/stimulus"

// Administratif (2026-10-21) — une cellule éditable EN LIGNE des listes Dépenses /
// Recettes, « façon Airtable » (vue `administratio/_cellule_editable`).
//
//   - md et plus : un clic (ou Entrée) remplace la valeur par le contrôle natif ;
//     la rangée n'ouvre PAS le panneau. Sous md, la cellule ne fait rien : le clic
//     remonte à la rangée, qui ouvre la fiche.
//   - Entrée, un choix dans une liste, ou quitter la cellule (Tab, clic ailleurs)
//     enregistrent ; Échap annule et rend la valeur stockée.
//   - Le serveur répond par la rangée entière (turbo_stream) : ce contrôleur est
//     alors remplacé, et `aRefocaliser` rend le focus à la même cellule.
//   - Le panneau ouvert sur la même pièce est rechargé après l'enregistrement.
let aRefocaliser = null

export default class extends Controller {
  static targets = ["affichage", "formulaire", "controle", "courante", "reseau", "gabarit"]
  static values = { field: String }

  connect() {
    const rangee = this.element.closest("tr")?.id
    if (aRefocaliser && aRefocaliser.rangee === rangee && aRefocaliser.field === this.fieldValue) {
      aRefocaliser = null
      if (!this.element.dataset.celluleErreur) this.affichageTarget.focus({ preventScroll: true })
    }
    // Refusée : le contrôle se rouvre avec la valeur refusée ; Échap rend la stockée.
    if (this.element.dataset.celluleErreur) {
      this.ouvrir()
      const rejete = this.element.dataset.celluleRejete
      const controle = this.controleTarget
      // Une liste ne peut montrer qu'une valeur qu'elle propose : sinon, la stockée.
      const montrable = controle.tagName !== "SELECT" || [...controle.options].some((o) => o.value === rejete)
      if (rejete !== undefined && "value" in controle && montrable) controle.value = rejete
    }
  }

  get large() { return window.matchMedia("(min-width: 768px)").matches }
  get ouvert() { return !this.formulaireTarget.hidden }

  ouvrir(event) {
    if (!this.large) return
    // Un lien posé dans l'affichage (la fiche du client) garde son geste.
    if (event?.target?.closest?.("a") && this.affichageTarget.contains(event.target)) return
    event?.stopPropagation()
    if (this.ouvert) return
    this.poserGabarit()
    this.initial = this.valeur()
    this.envoye = false
    // `invisible` et non `hidden` : l'affichage garde la largeur de la colonne, le
    // contrôle se pose PAR-DESSUS — la grille ne bouge pas pendant l'édition.
    this.affichageTarget.classList.add("invisible")
    this.formulaireTarget.hidden = false
    this.controleTarget.focus()
  }

  clavier(event) {
    if (event.target === this.affichageTarget && (event.key === "Enter" || event.key === " ")) {
      event.preventDefault()
      this.ouvrir(event)
      return
    }
    if (!this.ouvert) return
    if (event.key === "Escape") {
      event.preventDefault()
      event.stopPropagation() // le panneau latéral garde son Échap pour lui
      this.annuler()
    } else if (event.key === "Enter" && event.target.type !== "checkbox") {
      event.preventDefault()
      this.envoyer()
    }
  }

  // Une liste déroulante enregistre au choix ; un texte ou une date, à la sortie.
  change(event) {
    if (event.target.dataset.envoiAuChoix !== undefined) this.envoyer()
  }

  quitter(event) {
    if (this.formulaireTarget.contains(event.relatedTarget)) return
    this.envoyer()
  }

  envoyer() {
    if (!this.ouvert || this.envoye) return
    if (this.valeur() === this.initial) { this.fermer(); return }
    this.envoye = true
    const tr = this.element.closest("tr")
    this.couranteTarget.value = tr?.getAttribute("aria-current") === "true" ? "1" : ""
    this.urlPiece = tr?.dataset.rowLinkUrlValue
    aRefocaliser = { rangee: tr?.id, field: this.fieldValue }
    this.formulaireTarget.requestSubmit()
  }

  // Fin de l'envoi : la rangée est déjà remplacée si le serveur a répondu. Si ce
  // contrôleur est encore là, c'est que rien n'est revenu (réseau) : on le dit.
  fin(event) {
    const url = this.urlPiece
    if (event.detail.success && url) {
      const frame = document.getElementById("document_modal")
      if (frame?.querySelector(`[data-piece-drawer-url-value="${url}"]`)) frame.reload()
    }
    requestAnimationFrame(() => {
      if (!this.element.isConnected || event.detail.success) return
      if (event.detail.fetchResponse) return // 422 : la rangée refusée arrive par le flux
      this.envoye = false
      this.reseauTarget.classList.remove("hidden")
      this.controleTarget.classList.add("tn-cellule-controle-erreur")
    })
  }

  annuler() {
    this.formulaireTarget.reset()
    this.fermer()
    this.affichageTarget.focus({ preventScroll: true })
  }

  fermer() {
    this.formulaireTarget.hidden = true
    this.affichageTarget.classList.remove("invisible")
    if (this.hasGabaritTarget) this.gabaritTarget.replaceChildren()
  }

  // 2026-11-01 — le projet : la liste cherchable est rendue une seule fois par
  // page (`<template>`), puis clonée dans la cellule qu'on ouvre, la valeur
  // stockée déjà choisie. `select-search` s'y connecte et s'ouvre tout seul.
  poserGabarit() {
    if (!this.hasGabaritTarget || this.gabaritTarget.childElementCount) return
    const gabarit = document.getElementById(this.gabaritTarget.dataset.gabarit)
    if (!gabarit) return
    const copie = gabarit.content.cloneNode(true)
    const select = copie.querySelector("select")
    if (select) {
      const valeur = this.gabaritTarget.dataset.valeur || ""
      Array.from(select.options).forEach((o) => { o.defaultSelected = o.value === valeur })
      select.value = valeur
    }
    this.gabaritTarget.append(copie)
  }

  valeur() {
    return JSON.stringify(Array.from(new FormData(this.formulaireTarget)).filter(([k]) => k.startsWith("value")))
  }
}
