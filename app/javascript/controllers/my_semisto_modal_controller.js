import { Controller } from "@hotwired/stimulus"

// Modal Semos du portail My Semisto — pilote un <dialog> natif. Léger : ouvre en
// modal (backdrop + focus trap natifs), ferme au bouton, à l'Échap (natif) ou au
// clic sur le fond. Aucune dépendance externe.
export default class extends Controller {
  static targets = ["dialog"]
  static values = { openOnConnect: Boolean }

  // La fiche membre de l'annuaire (ISC-276) arrive par Turbo Frame et doit s'ouvrir
  // seule. La modal Semos, elle, s'ouvre au clic → openOnConnect reste false.
  connect() {
    if (this.openOnConnectValue) this.open()
  }

  open() {
    if (this.hasDialogTarget && typeof this.dialogTarget.showModal === "function") {
      this.dialogTarget.showModal()
    }
  }

  close() {
    if (this.hasDialogTarget) this.dialogTarget.close()
  }

  // Ferme si le clic tombe en dehors du contenu (sur le backdrop du <dialog>).
  backdrop(event) {
    if (event.target === this.dialogTarget) this.dialogTarget.close()
  }
}
