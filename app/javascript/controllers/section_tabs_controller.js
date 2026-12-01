import { Controller } from "@hotwired/stimulus"

// Section tabs — passer d'un onglet à l'autre d'une lentille SANS quitter la page.
//
// Retour terrain (Mohammad, coordination Academy, 2026-10-05) : cliquer sur
// « Planning » depuis « Activités » donnait l'impression de quitter la page —
// le titre changeait et la visite Turbo remontait tout en haut. L'en-tête est
// désormais constant (cf. academio/_header) ; il reste la position : une visite
// « advance » remet le défilement à zéro. On la note au clic et on la rend une
// fois la nouvelle page affichée, si bien que seule la partie sous les onglets
// change. L'URL change quand même : chaque section garde son lien direct.
//
// `turbo:load` et non `connect()` : Turbo remonte en haut APRÈS avoir inséré le
// nouveau corps, donc après la connexion des contrôleurs. Restaurer plus tôt,
// c'est se faire écraser.
//
// Redesign 2026-10-24 (`shared/_section_tabs`) : sous 1024 px la rangée
// d'onglets défile ; l'onglet courant y est ramené au chargement, sans
// animation.
let pending = null

export default class extends Controller {
  static targets = ["rangee", "courant"]

  connect() {
    if (!this.hasRangeeTarget) return
    this.fondu = () => this.majFondu()
    this.rangeeTarget.addEventListener("scroll", this.fondu, { passive: true })
    window.addEventListener("resize", this.fondu)
    this.ramenerCourant()
    this.majFondu()
  }

  disconnect() {
    if (!this.fondu) return
    this.rangeeTarget?.removeEventListener("scroll", this.fondu)
    window.removeEventListener("resize", this.fondu)
  }

  // Le fondu de droite n'a de sens que s'il reste des onglets cachés à droite.
  majFondu() {
    const r = this.rangeeTarget
    this.element.dataset.fondu = String(r.scrollLeft + r.clientWidth < r.scrollWidth - 2)
  }

  ramenerCourant() {
    if (!this.hasCourantTarget) return
    const rangee = this.rangeeTarget
    if (rangee.scrollWidth <= rangee.clientWidth) return
    const onglet = this.courantTarget
    if (onglet.offsetLeft < rangee.scrollLeft) {
      rangee.scrollLeft = onglet.offsetLeft - 16
    } else if (onglet.offsetLeft + onglet.offsetWidth > rangee.scrollLeft + rangee.clientWidth) {
      rangee.scrollLeft = onglet.offsetLeft + onglet.offsetWidth - rangee.clientWidth + 32
    }
  }

  remember(event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

    pending = window.scrollY
    document.addEventListener("turbo:load", () => {
      if (pending === null) return
      window.scrollTo(0, pending)
      pending = null
    }, { once: true })
  }
}
