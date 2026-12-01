import { Controller } from "@hotwired/stimulus"

// #738 — déplacer au glisser le rang AU-DESSUS des tâches : les LISTES d'un
// todoset entre elles, et les GROUPES à l'intérieur de leur liste. Même forme
// que `todo_drag` (ISC-613) et `subtask_reorder` (ISC-126) : on réarrange le
// DOM au lâcher, puis on PATCH l'ordre COMPLET du conteneur — relu du DOM
// vivant, jamais deviné côté serveur.
//
// Deux rangs, un seul contrôleur, mais deux jeux d'actions distincts : une
// liste ne se saisit que par son en-tête de liste, un groupe que par son
// en-tête de groupe. Un geste engagé sur un rang laisse l'autre inerte (son
// `dragOver` sort sans `preventDefault`, donc aucun lâcher n'y est permis) —
// c'est ce qui empêche un groupe d'être déposé au niveau des listes.
//
// La poignée est l'EN-TÊTE, comme chez eux : la liste (ou le groupe) entière
// suit. L'unité déplacée, elle, est le bloc complet — le <turbo-frame> de la
// liste, le <div> du groupe — qui transporte tâches, plis et formulaires
// ouverts avec lui.
export default class extends Controller {
  // ── Les LISTES d'un todoset ────────────────────────────────────────────
  listDragStart(event) {
    this.list = this.listUnitOf(event.currentTarget)
    this.arm(event, this.list)
  }

  // Le survol et le lâcher sont portés par le BLOC de liste entier (tâches
  // comprises), pas par son seul en-tête : lâcher sur les tâches de la voisine
  // est le geste naturel, et c'était un refus muet. Le filet `.tn-drop-line`
  // des tâches dit où la liste atterrira.
  listDragOver(event) {
    if (!this.list) return
    this.allowDrop(event)
    const box = this.listContainerOf(event.currentTarget)
    const ref = this.listUnitOf(event.currentTarget)
    if (!ref || ref === this.list) return this.clearLine()
    this.placeLine(ref, this.isAfter(box, event))
  }

  listDrop(event) {
    if (!this.list) return
    event.preventDefault()
    event.stopPropagation()
    this.clearLine()
    // La BOÎTE mesurée est le bloc de liste, pas le <turbo-frame> qui l'enveloppe :
    // celui-ci est en `display: contents`, donc SANS boîte — son
    // getBoundingClientRect() est tout à zéro et « avant ou après ? » répondait
    // toujours « après ». L'unité déplacée reste le frame ; seule la mesure change.
    const box = this.listContainerOf(event.currentTarget)
    const ref = this.listUnitOf(event.currentTarget)
    if (!ref || ref === this.list) return
    this.placeBeside(this.list, ref, box, event)
    this.pushLists()
  }

  // ── Les GROUPES, dans LEUR liste ───────────────────────────────────────
  groupDragStart(event) {
    this.group = this.groupUnitOf(event.currentTarget)
    this.groupHome = this.listContainerOf(this.group)
    this.arm(event, this.group)
    // Sans quoi le geste remonterait aussi au rang des listes : l'en-tête de
    // groupe vit DANS le bloc de liste.
    event.stopPropagation()
  }

  groupDragOver(event) {
    if (this.group) this.allowDrop(event)
  }

  groupDrop(event) {
    if (!this.group) return
    event.preventDefault()
    event.stopPropagation()
    const ref = this.groupUnitOf(event.currentTarget)
    // Un groupe ne change pas de liste par ce geste : hors de SA liste, on ne
    // touche à rien — le bloc reste où il était (#738, périmètre).
    if (!ref || ref === this.group) return
    if (this.listContainerOf(ref) !== this.groupHome) return
    this.placeBeside(this.group, ref, ref, event)
    this.pushGroups(this.groupHome)
  }

  dragEnd() {
    this.clearLine()
    this.lifted?.classList.remove("opacity-40")
    this.lifted = null
    this.list = null
    this.group = null
    this.groupHome = null
  }

  // ── Mécanique commune ──────────────────────────────────────────────────
  arm(event, unit) {
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox exige une donnée
    // L'estompe va sur une BOÎTE : le <turbo-frame> d'une liste est en
    // `display: contents`, une opacité posée sur lui ne se voit pas.
    this.lifted = unit?.matches("turbo-frame") ? unit.querySelector("[data-todolist-drag-list-id]") : unit
    requestAnimationFrame(() => this.lifted?.classList.add("opacity-40"))
  }

  allowDrop(event) {
    event.preventDefault()
    event.stopPropagation()
    event.dataTransfer.dropEffect = "move"
  }

  // Avant ou après le repère, selon la moitié visée — comme le drag des tâches.
  // `ref` est l'unité à déplacer autour, `box` l'élément qu'on MESURE : les deux
  // coïncident sauf pour une liste, dont l'unité (le <turbo-frame>) n'a pas de boîte.
  placeBeside(unit, ref, box, event) {
    const after = this.isAfter(box || ref, event)
    ref.parentNode.insertBefore(unit, after ? ref.nextSibling : ref)
  }

  isAfter(box, event) {
    const rect = box.getBoundingClientRect()
    return event.clientY > rect.top + rect.height / 2
  }

  // Le filet d'atterrissage d'une liste — le même que celui des tâches
  // (`application.css`, `.tn-drop-line`), posé entre deux blocs de liste.
  placeLine(ref, after) {
    if (!this.line) {
      this.line = document.createElement("div")
      this.line.className = "tn-drop-line"
      this.line.setAttribute("aria-hidden", "true")
      this.line.dataset.testid = "todolist-drop-line"
    }
    const point = after ? ref.nextSibling : ref
    if (this.line.nextSibling !== point && this.line !== point) ref.parentNode.insertBefore(this.line, point)
  }

  clearLine() { this.line?.remove() }

  pushLists() {
    const order = [...this.element.querySelectorAll("[data-todolist-drag-list-id]")]
      .map((el, position) => ({ id: Number(el.dataset.todolistDragListId), position }))
    this.patch(`/todosets/${this.element.dataset.todolistDragTodosetId}/todolists/reorder`, order)
  }

  pushGroups(listContainer) {
    const order = [...listContainer.querySelectorAll("[data-todolist-drag-group-id]")]
      .map((el, position) => ({ id: Number(el.dataset.todolistDragGroupId), position }))
    this.patch(`/todolists/${listContainer.dataset.todolistDragListId}/todo_groups/reorder`, order)
  }

  patch(url, order) {
    fetch(url, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content,
        Accept: "application/json"
      },
      body: JSON.stringify({ order }),
      credentials: "same-origin"
    })
  }

  // L'unité d'une liste est son bloc entier — le <turbo-frame> qui l'enveloppe
  // porte l'état de ses formulaires ouverts.
  listUnitOf(el) {
    const container = el.closest("[data-todolist-drag-list-id]")
    return container?.closest("turbo-frame") || container
  }

  groupUnitOf(el) { return el.closest("[data-todolist-drag-group-id]") }
  listContainerOf(el) { return el?.closest("[data-todolist-drag-list-id]") }
}
