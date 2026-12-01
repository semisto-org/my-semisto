import { Controller } from "@hotwired/stimulus"

// #812 — les rangées d'invités du formulaire « Personnes & rôles ».
//
// « + » clone le gabarit `<template>` ; « ✕ » retire la rangée. Rien n'est
// persisté ici — ce sont des champs d'un formulaire pas encore posté, donc pas
// de `_destroy` à cocher comme dans les ventilations de dépense : on supprime
// le nœud, et le paramètre disparaît avec lui.
//
// Sans JavaScript, la première rangée reste pleinement fonctionnelle et le
// `<template>` n'est jamais soumis (son contenu n'est pas dans le document) :
// on invite alors une personne à la fois, exactement comme avant.
export default class extends Controller {
  static targets = ["rows", "template"]

  add(event) {
    event.preventDefault()
    this.rowsTarget.appendChild(this.templateTarget.content.cloneNode(true))
  }

  remove(event) {
    event.preventDefault()
    event.target.closest("[data-invitee-row]")?.remove()
  }
}
