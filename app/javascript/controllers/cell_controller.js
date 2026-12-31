import { Controller } from "@hotwired/stimulus"

// Administratif (2026-10-21) — une cellule éditable EN LIGNE des listes Dépenses /
// Recettes, « façon Airtable » (vue `administratio/_editable_cell`).
//
//   - md et plus : un clic (ou Entrée) remplace la valeur par le contrôle natif ;
//     la rangée n'ouvre PAS le panneau. Sous md, la cellule ne fait rien : le clic
//     remonte à la rangée, qui ouvre la fiche.
//   - Entrée, un choix dans une liste, ou quitter la cellule (Tab, clic ailleurs)
//     enregistrent ; Échap annule et rend la valeur stockée.
//   - Le serveur répond par la rangée entière (turbo_stream) : ce contrôleur est
//     alors remplacé, et `aRefocaliser` rend le focus à la même cellule.
//   - Le panneau ouvert sur la même pièce est rechargé après l'enregistrement.
let toRefocus = null

export default class extends Controller {
  static targets = ["display", "form", "control", "current", "network", "template"]
  static values = { field: String }

  connect() {
    const row = this.element.closest("tr")?.id
    if (toRefocus && toRefocus.row === row && toRefocus.field === this.fieldValue) {
      toRefocus = null
      if (!this.element.dataset.cellError) this.displayTarget.focus({ preventScroll: true })
    }
    // Refusée : le contrôle se rouvre avec la valeur refusée ; Échap rend la stockée.
    if (this.element.dataset.cellError) {
      this.open()
      const rejected = this.element.dataset.cellRejected
      const control = this.controlTarget
      // Une liste ne peut montrer qu'une valeur qu'elle propose : sinon, la stockée.
      const showable = control.tagName !== "SELECT" || [...control.options].some((o) => o.value === rejected)
      if (rejected !== undefined && "value" in control && showable) control.value = rejected
    }
  }

  get large() { return window.matchMedia("(min-width: 768px)").matches }
  get isOpen() { return !this.formTarget.hidden }

  open(event) {
    if (!this.large) return
    // Un lien posé dans l'affichage (la fiche du client) garde son geste.
    if (event?.target?.closest?.("a") && this.displayTarget.contains(event.target)) return
    event?.stopPropagation()
    if (this.isOpen) return
    this.placeTemplate()
    this.initial = this.value()
    this.sent = false
    // `invisible` et non `hidden` : l'affichage garde la largeur de la colonne, le
    // contrôle se pose PAR-DESSUS — la grille ne bouge pas pendant l'édition.
    this.displayTarget.classList.add("invisible")
    this.formTarget.hidden = false
    this.controlTarget.focus()
  }

  keyboard(event) {
    if (event.target === this.displayTarget && (event.key === "Enter" || event.key === " ")) {
      event.preventDefault()
      this.open(event)
      return
    }
    if (!this.isOpen) return
    if (event.key === "Escape") {
      event.preventDefault()
      event.stopPropagation() // le panneau latéral garde son Échap pour lui
      this.cancel()
    } else if (event.key === "Enter" && event.target.type !== "checkbox") {
      event.preventDefault()
      this.send()
    }
  }

  // Une liste déroulante enregistre au choix ; un texte ou une date, à la sortie.
  change(event) {
    if (event.target.dataset.sendOnChoice !== undefined) this.send()
  }

  quit(event) {
    if (this.formTarget.contains(event.relatedTarget)) return
    this.send()
  }

  send() {
    if (!this.isOpen || this.sent) return
    if (this.value() === this.initial) { this.close(); return }
    this.sent = true
    const tr = this.element.closest("tr")
    this.currentTarget.value = tr?.getAttribute("aria-current") === "true" ? "1" : ""
    this.recordUrl = tr?.dataset.rowLinkUrlValue
    toRefocus = { row: tr?.id, field: this.fieldValue }
    this.formTarget.requestSubmit()
  }

  // Fin de l'envoi : la rangée est déjà remplacée si le serveur a répondu. Si ce
  // contrôleur est encore là, c'est que rien n'est revenu (réseau) : on le dit.
  end(event) {
    const url = this.recordUrl
    if (event.detail.success && url) {
      const frame = document.getElementById("document_modal")
      if (frame?.querySelector(`[data-record-drawer-url-value="${url}"]`)) frame.reload()
    }
    requestAnimationFrame(() => {
      if (!this.element.isConnected || event.detail.success) return
      if (event.detail.fetchResponse) return // 422 : la rangée refusée arrive par le flux
      this.sent = false
      this.networkTarget.classList.remove("hidden")
      this.controlTarget.classList.add("tn-cell-control-error")
    })
  }

  cancel() {
    this.formTarget.reset()
    this.close()
    this.displayTarget.focus({ preventScroll: true })
  }

  close() {
    this.formTarget.hidden = true
    this.displayTarget.classList.remove("invisible")
    if (this.hasTemplateTarget) this.templateTarget.replaceChildren()
  }

  // 2026-11-01 — le projet : la liste cherchable est rendue une seule fois par
  // page (`<template>`), puis clonée dans la cellule qu'on ouvre, la valeur
  // stockée déjà choisie. `select-search` s'y connecte et s'ouvre tout seul.
  placeTemplate() {
    if (!this.hasTemplateTarget || this.templateTarget.childElementCount) return
    const template = document.getElementById(this.templateTarget.dataset.template)
    if (!template) return
    const copy = template.content.cloneNode(true)
    const select = copy.querySelector("select")
    if (select) {
      const value = this.templateTarget.dataset.value || ""
      Array.from(select.options).forEach((o) => { o.defaultSelected = o.value === value })
      select.value = value
    }
    this.templateTarget.append(copy)
  }

  value() {
    return JSON.stringify(Array.from(new FormData(this.formTarget)).filter(([k]) => k.startsWith("value")))
  }
}
