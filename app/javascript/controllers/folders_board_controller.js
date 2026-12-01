import { Controller } from "@hotwired/stimulus"

// #824 — la rangée de dossiers de l'accueil, en glisser-déposer. Deux gestes
// vivent ici parce qu'ils partagent les mêmes cibles :
//
//   • glisser une CARTE PROJET sur une carte dossier la range dedans ; la
//     glisser sur la zone « Sans dossier » l'en sort. Patron `card_drag` : la
//     carte porte son propre formulaire caché, on pose la valeur et on soumet
//     — Turbo recharge l'accueil, compteurs à jour.
//   • glisser une CARTE DOSSIER réordonne la rangée. Patron `tools_reorder` :
//     on recalcule l'ordre depuis le DOM et on PATCHe la rangée entière.
//
// Le `select` du menu réglages de chaque projet reste le chemin sans souris.
export default class extends Controller {
  static targets = ["folder", "project", "strip", "unfiled"]
  static values = { reorderUrl: String }

  // — Départ du glissement ————————————————————————————————————————————

  startProject(event) {
    this.dragging = event.currentTarget
    this.kind = "project"
    this.beginDrag(event)
    // La zone « Sans dossier » n'apparaît que pendant le glissement : hors de
    // ce geste, elle n'est qu'un rectangle vide de plus sur l'accueil.
    this.element.classList.add("is-filing")
  }

  startFolder(event) {
    this.dragging = event.currentTarget
    this.kind = "folder"
    this.beginDrag(event)
  }

  beginDrag(event) {
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox exige une donnée
    requestAnimationFrame(() => this.dragging?.classList.add("opacity-40"))
  }

  end() {
    this.dragging?.classList.remove("opacity-40")
    this.dragging = null
    this.kind = null
    this.element.classList.remove("is-filing")
    this.clearHighlights()
  }

  // — Survol ——————————————————————————————————————————————————————————

  over(event) {
    if (!this.dragging) return
    // Un dossier ne se dépose pas sur la zone « Sans dossier » : elle ne range
    // que des projets. Ne pas `preventDefault` = le lâcher est refusé.
    if (this.kind === "folder" && event.currentTarget === this.unfiledTarget) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    event.currentTarget.classList.add("is-drag-over")
  }

  leave(event) {
    // `dragleave` part aussi quand le pointeur entre dans un enfant — on ne
    // nettoie que sur une vraie sortie.
    if (!event.currentTarget.contains(event.relatedTarget)) {
      event.currentTarget.classList.remove("is-drag-over")
    }
  }

  // — Lâcher ——————————————————————————————————————————————————————————

  // Lâcher sur une carte dossier : range le projet, ou réordonne la rangée.
  dropOnFolder(event) {
    if (!this.dragging) return
    event.preventDefault()
    const target = event.currentTarget
    this.clearHighlights()

    if (this.kind === "project") {
      this.fileInto(target.dataset.folderId)
    } else if (this.kind === "folder" && target !== this.dragging) {
      this.reorderBefore(target, event.clientX)
    }
  }

  // Lâcher sur « Sans dossier » : sort le projet de son dossier.
  dropOnUnfiled(event) {
    if (!this.dragging || this.kind !== "project") return
    event.preventDefault()
    this.clearHighlights()
    this.fileInto("")
  }

  // — Persistance —————————————————————————————————————————————————————

  // Le formulaire caché de la carte porte le PATCH ; Turbo suit la redirection
  // et l'accueil se re-rend, compteurs compris.
  fileInto(folderId) {
    const form = this.dragging.querySelector("form[data-folder-filing]")
    if (!form) return
    const field = form.querySelector('[name="folder_id"]')
    if (field.value === folderId) return // rien n'a changé : pas d'aller-retour
    field.value = folderId
    form.requestSubmit()
  }

  // Insère la carte glissée avant ou après la carte visée (selon le côté où on
  // a lâché), puis PATCHe l'ordre entier relu depuis le DOM.
  reorderBefore(target, clientX) {
    const rect = target.getBoundingClientRect()
    const after = clientX > rect.left + rect.width / 2
    target.parentNode.insertBefore(this.dragging, after ? target.nextSibling : target)
    this.persistOrder()
  }

  persistOrder() {
    if (!this.reorderUrlValue) return

    const order = this.folderTargets.map((card, position) => ({
      id: Number(card.dataset.folderId),
      position
    }))

    fetch(this.reorderUrlValue, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content,
        "Accept": "application/json"
      },
      body: JSON.stringify({ order }),
      credentials: "same-origin"
    })
  }

  clearHighlights() {
    this.folderTargets.forEach((c) => c.classList.remove("is-drag-over"))
    if (this.hasUnfiledTarget) this.unfiledTarget.classList.remove("is-drag-over")
  }
}
