import { Controller } from "@hotwired/stimulus"

// 7b.4-V1 T3 (ISC-497/498) — le panneau de composition d'un patch : réception
// du drag depuis le rail palette, surlignage croisé coupe⇄composition, et
// synchronisation de l'étiquette canvas (le frame connaît les chiffres frais,
// l'étiquette SVG vit hors du frame).
export default class extends Controller {
  static targets = ["dropzone", "dropForm", "dropItemId"]
  static values = { patchId: String, label: String, level: String }

  BADGE_FILLS = { blocking: "fill-red-600", warning: "fill-amber-500", info: "fill-sky-500" }
  HIGHLIGHT = ["ring-2", "ring-brand-500"]

  connect() {
    this.syncCanvasLabel()
  }

  // ── Drop depuis le rail palette ───────────────────────────────────────
  dragOver(event) {
    event.preventDefault()
    this.dropzoneTarget.classList.add("border-brand-500", "bg-brand-50")
  }

  dragLeave() {
    this.dropzoneTarget.classList.remove("border-brand-500", "bg-brand-50")
  }

  drop(event) {
    event.preventDefault()
    this.dragLeave()
    const id = event.dataTransfer.getData("text/plain")
    if (!id) return
    this.dropItemIdTarget.value = id
    this.dropFormTarget.requestSubmit()
  }

  // ── Surlignage croisé coupe⇄composition (délégué au conteneur) ────────
  highlight(event) { this.paintRef(event, true) }
  unhighlight(event) { this.paintRef(event, false) }

  paintRef(event, on) {
    const ref = event.target.closest?.("[data-specimen-ref]")?.dataset.specimenRef
    if (!ref) return
    this.element.querySelectorAll(`[data-specimen-ref="${CSS.escape(ref)}"]`).forEach((el) => {
      el.classList.toggle(this.HIGHLIGHT[0], on)
      el.classList.toggle(this.HIGHLIGHT[1], on)
    })
  }

  // ── Étiquette canvas du patch (texte, largeur, pastille d'alerte) ─────
  syncCanvasLabel() {
    if (!this.patchIdValue) return
    const g = document.querySelector(`[data-patch-id="${CSS.escape(this.patchIdValue)}"] [data-patch-label]`)
    if (!g) return
    const text = g.querySelector("[data-label-text]")
    const bg = g.querySelector("[data-label-bg]")
    const badge = g.querySelector("[data-label-badge]")
    const label = this.labelValue
    if (text && bg && label) {
      text.textContent = label
      const x = Number(text.getAttribute("x"))
      bg.setAttribute("x", x - label.length * 3.6 - 8)
      bg.setAttribute("width", label.length * 7.2 + 16)
      if (badge) badge.setAttribute("cx", x - label.length * 3.6 - 16)
    }
    if (badge) {
      Object.values(this.BADGE_FILLS).forEach((c) => badge.classList.remove(c))
      const fill = this.BADGE_FILLS[this.levelValue]
      if (fill) {
        badge.classList.add(fill)
        badge.style.display = ""
      } else {
        badge.style.display = "none"
      }
    }
  }
}
