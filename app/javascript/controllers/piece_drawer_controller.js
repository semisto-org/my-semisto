import { Controller } from "@hotwired/stimulus"

// Administratif façon Stripe, PR 4 — la fiche d'une pièce (dépense, recette) en
// PANNEAU LATÉRAL, chargée dans le turbo-frame `document_modal` des listes.
//
//   - lg et plus : `dialog.show()`, NON modal — la liste reste vivante à gauche :
//     un clic sur une autre rangée remplace la fiche sans refermer le panneau,
//     J / K passent à la pièce suivante / précédente de la page.
//   - sous lg : `showModal()`, plein écran (focus piégé par le navigateur).
//   - Échap ou × referment (animé, comme `modal_controller`) et VIDENT la frame.
//     Un clic dans la liste ne referme pas : il dit « montre-moi celle-là ».
//   - L'adresse porte `?piece=<id>` tant que le panneau est ouvert (lien
//     partageable) ; la liste rouvre le panneau au chargement.
//
// Quand la frame change de pièce, ce contrôleur se déconnecte et un nouveau se
// connecte : `ouvert` (au niveau du module) évite de rejouer la glissade.
let ouvert = false

export default class extends Controller {
  static targets = ["dialog", "title"]
  static values = { pieceId: String, url: String }

  connect() {
    this.dialogTarget.addEventListener("cancel", this.onCancel)
    document.addEventListener("keydown", this.onKeydown)
    this.open()
  }

  disconnect() {
    this.dialogTarget.removeEventListener("cancel", this.onCancel)
    document.removeEventListener("keydown", this.onKeydown)
    if (this.closeTimeout) clearTimeout(this.closeTimeout)
  }

  open() {
    const dialog = this.dialogTarget
    const large = window.matchMedia("(min-width: 1024px)").matches
    if (ouvert) dialog.classList.add("is-open") // déjà ouvert : pas de glissade
    large ? dialog.show() : dialog.showModal()
    if (!ouvert) requestAnimationFrame(() => requestAnimationFrame(() => dialog.classList.add("is-open")))
    ouvert = true
    this.marquerRangee()
    this.ecrireAdresse(this.pieceIdValue)
    if (this.hasTitleTarget) this.titleTarget.focus({ preventScroll: true })
  }

  close() {
    const dialog = this.dialogTarget
    if (!dialog.open || dialog.classList.contains("is-closing")) return
    ouvert = false
    dialog.classList.remove("is-open")
    dialog.classList.add("is-closing")
    const rangee = this.rangeeCourante()
    this.closeTimeout = setTimeout(() => {
      dialog.classList.remove("is-closing")
      dialog.close()
      this.marquerRangee(null)
      this.ecrireAdresse(null)
      rangee?.querySelector("a")?.focus({ preventScroll: true })
      this.element.closest("turbo-frame")?.replaceChildren()
    }, this.closeDurationMs())
  }

  onCancel = (event) => {
    event.preventDefault()
    this.close()
  }

  onKeydown = (event) => {
    if (!this.dialogTarget.open || event.defaultPrevented) return
    if (event.metaKey || event.ctrlKey || event.altKey) return
    if (event.key === "Escape") {
      // Une autre boîte modale ouverte par-dessus (confirmation) garde son Échap.
      if (document.querySelector("dialog[open]:modal:not(.tn-drawer)")) return
      event.preventDefault()
      this.close()
      return
    }
    if (event.key !== "j" && event.key !== "k") return
    // En édition (2026-11-01), J / K ne quittent pas un formulaire en cours.
    if (this.dialogTarget.querySelector("[data-controller~='drawer-form']")) return
    if (event.target.closest("input, textarea, select, [contenteditable]")) return
    if (!window.matchMedia("(min-width: 1024px)").matches) return
    const rangees = this.rangees()
    const i = rangees.indexOf(this.rangeeCourante())
    const suivante = rangees[i + (event.key === "j" ? 1 : -1)]
    if (i < 0 || !suivante) return
    event.preventDefault()
    window.Turbo?.visit(suivante.dataset.rowLinkUrlValue, { frame: "document_modal" })
  }

  rangees() {
    return Array.from(document.querySelectorAll("tr[data-row-link-frame-value='document_modal'][data-row-link-url-value]"))
  }

  rangeeCourante() {
    return this.rangees().find((r) => r.dataset.rowLinkUrlValue === this.urlValue)
  }

  marquerRangee(rangee = this.rangeeCourante()) {
    this.rangees().forEach((r) => r.removeAttribute("aria-current"))
    rangee?.setAttribute("aria-current", "true")
  }

  ecrireAdresse(id) {
    const url = new URL(window.location.href)
    if (!document.querySelector("tr[data-row-link-frame-value='document_modal']")) return // page sans liste
    id ? url.searchParams.set("piece", id) : url.searchParams.delete("piece")
    if (url.href !== window.location.href) window.history.replaceState(window.history.state, "", url)
  }

  closeDurationMs() {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return 0
    const ms = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--duration-quick"))
    return Number.isFinite(ms) ? ms : 150
  }
}
