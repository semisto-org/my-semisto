import { Controller } from "@hotwired/stimulus"

// ISC-811 (T2 Réunions) — le formulaire d'ajout à l'ordre du jour : UN
// formulaire pour deux natures. Quand « Pause » est choisi, le porteur
// disparaît (D10 : une pause n'a jamais de porteur — le serveur le refuse de
// toute façon, on évite juste de proposer un champ qui finirait en erreur) et
// le titre devient optionnel (« Pause » par défaut).
//
// #1254 — le DESCRIPTIF suit la même règle que le porteur : une pause n'en a
// jamais (on ne décrit pas un café). Le volet disparaît ET son éditeur est
// DÉSARMÉ : `lexxy-editor` est un élément form-associated, son attribut
// `disabled` le retire de la soumission — un champ caché mais soumis serait un
// mensonge, exactement comme pour le porteur. Le refus qui compte reste au
// modèle (`pause_sans_descriptif`).
export default class extends Controller {
  static targets = ["kind", "title", "owner", "description"]

  connect() { this.kindChanged() }

  kindChanged() {
    if (!this.hasKindTarget) return
    const pause = this.kindTarget.value === "pause"
    if (this.hasOwnerTarget) {
      this.ownerTarget.hidden = pause
      this.ownerTarget.disabled = pause // un champ caché mais soumis serait un mensonge
      if (pause) this.ownerTarget.value = ""
    }
    if (this.hasDescriptionTarget) {
      this.descriptionTarget.hidden = pause
      this.descriptionTarget.querySelectorAll("lexxy-editor").forEach((editor) => {
        editor.toggleAttribute("disabled", pause)
      })
    }
    if (this.hasTitleTarget) {
      this.titleTarget.placeholder = pause
        ? this.titleTarget.dataset.pausePlaceholder || this.titleTarget.placeholder
        : this.titleTarget.dataset.pointPlaceholder || this.titleTarget.placeholder
    }
  }
}
