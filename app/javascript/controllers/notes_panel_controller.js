import { Controller } from "@hotwired/stimulus"

// ISC-1445 (2026-09-21) — LA COLONNE DE NOTES SUIT LE POINT EN COURS, ET
// LAISSE REGARDER AILLEURS. Posé sur la grille de la réunion en cours, qui
// contient à la fois la section ODJ (diffusée) et la frame du panneau :
//
//   • `cursor` est un span DANS le HTML diffusé de l'ODJ (`_stream`), qui
//     porte l'id du point courant et l'URL de son panneau. À chaque diffusion
//     il se reconnecte, et `cursorTargetConnected` voit le changement — sans
//     observer le DOM, sans polling ;
//   • `panel` est le contenu de la frame, qui dit quel point il montre ;
//   • une PUCE (`pin`) montre un autre point. Retouche Michael du 2026-09-21 :
//     pas de bouton « revenir » — dès que le point en cours CHANGE, la colonne
//     suit à nouveau. Regarder ailleurs vaut pour le point en cours d'alors,
//     pas pour toute la réunion.
export default class extends Controller {
  static targets = [ "cursor", "panel", "frame" ]
  static values = { pinned: { type: Number, default: 0 } }

  cursorTargetConnected(element) {
    const itemId = Number(element.dataset.itemId || 0)
    // Le point en cours a changé depuis qu'on a épinglé : on suit à nouveau.
    if (this.pinnedValue > 0 && itemId !== this.currentId && this.currentId !== undefined) this.pinnedValue = 0
    this.currentId = itemId
    this.#suivre(element)
  }

  pin(event) {
    this.pinnedValue = Number(event.params.item || 0)
  }

  #suivre(cursor) {
    if (this.pinnedValue > 0 || !this.hasFrameTarget) return
    const itemId = Number(cursor.dataset.itemId || 0)
    const url = cursor.dataset.url
    const montre = Number(this.hasPanelTarget ? this.panelTarget.dataset.notesPanelItem || 0 : 0)
    if (!url || !itemId || itemId === montre) return
    this.frameTarget.src = url
  }
}
