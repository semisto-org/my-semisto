import { Controller } from "@hotwired/stimulus"

// ISC-124/126 — adds subtask ROWS on a creation/edition form (card form and
// todo form both render it). Each row is cloned from a <template> with an
// incrementing index so the fields post as subtask params and become child
// Todo recordings server-side — no parallel architecture. Renamed from
// `card-subtasks` (T-j): the name lied on the todo form since #598.
//
// PASSE DU 2026-08-28 — deux manques qui coûtaient un geste à chaque ligne :
//
// · ENTRÉE soumettait le formulaire de la TÂCHE. Écrire trois sous-tâches
//   demandait donc trois allers-retours à la souris (taper, viser « Ajouter une
//   sous-tâche », taper). Entrée ouvre maintenant la ligne suivante et y pose le
//   curseur — le réflexe de toute liste. Le formulaire s'envoie toujours par son
//   bouton, jamais par surprise depuis un champ de sous-tâche.
//
// · UNE LIGNE DE TROP NE SE RETIRAIT PAS sur le formulaire de tâche : `remove`
//   existait depuis la fiche carte, aucun bouton ne l'appelait. Le vidage du
//   champ n'était pas une sortie non plus — un champ vide n'est pas une erreur,
//   mais il laisse une ligne fantôme sous les yeux jusqu'à l'envoi.
export default class extends Controller {
  static targets = ["list", "template"]

  connect() {
    this.index = 0
  }

  add(event) {
    event.preventDefault()
    this.appendRow()
  }

  // Entrée = la ligne suivante. Sauf si le champ est vide : on ne fabrique pas
  // une ligne vide sous une ligne vide, et laisser passer l'envoi là serait
  // exactement ce qu'attend qui a fini d'écrire.
  addOnEnter(event) {
    if (event.key !== "Enter" || event.isComposing) return
    event.preventDefault()
    if (!event.target.value.trim()) return
    this.appendRow()
  }

  remove(event) {
    event.preventDefault()
    const row = event.target.closest("[data-subtask-rows-row]")
    const list = row?.parentElement
    row?.remove()
    // Le focus ne doit pas retomber sur le <body> : on le rend à la ligne qui
    // reste, sinon la tabulation repart du haut du formulaire.
    list?.querySelector("input")?.focus()
  }

  // ISC-896 — « Annuler » du formulaire de sous-tâche : on vide ce qu'on venait
  // d'écrire et on referme le repli. Les sous-tâches DÉJÀ LÀ ne sont pas
  // touchées — elles ne sont pas une saisie en cours, et les effacer d'un
  // « Annuler » serait exactement le geste qu'on n'a pas demandé.
  cancel(event) {
    event.preventDefault()
    this.listTarget.querySelectorAll("[data-subtask-rows-row]").forEach((row, i) => {
      if (i === 0) row.querySelectorAll("input, select").forEach((f) => { f.value = "" })
      else row.remove()
    })
    const fold = this.element.closest("details")
    if (fold) fold.open = false
  }

  appendRow() {
    const html = this.templateTarget.innerHTML.replaceAll("__INDEX__", this.index++)
    this.listTarget.insertAdjacentHTML("beforeend", html)
    const row = this.listTarget.lastElementChild
    row?.querySelector("input, select")?.focus()
  }
}
