import { Controller } from "@hotwired/stimulus"

// L'INFOBULLE DE LA FRISE ACADEMY (2026-10-28, Michael : « au mouseover, une
// petite box avec les infos les plus importantes » — puis le nom de la période
// sur les congés).
//
// Posé une fois sur la frise : chaque bloc `[data-timeline-tooltip-trigger]`
// porte son contenu dans un <template>, rendu par le serveur ; au survol (ou au
// focus clavier) on le recopie dans la bulle. La bulle est `fixed` : la frise
// défile à l'horizontale sur téléphone, et son conteneur rognerait une bulle
// `absolute`. Placée au-dessus du bloc, retournée dessous s'il n'y a pas la
// place, contrainte à la fenêtre.
export default class extends Controller {
  static targets = ["bubble"]
  static MARGIN = 8

  connect() {
    this.hide = this.hide.bind(this)
    window.addEventListener("scroll", this.hide, true)
  }

  disconnect() {
    window.removeEventListener("scroll", this.hide, true)
    this.hide()
  }

  show(event) {
    const trigger = event.target.closest("[data-timeline-tooltip-trigger]")
    if (!trigger || !this.element.contains(trigger)) return
    if (trigger === this.current) return

    const template = trigger.querySelector(":scope > template")
    if (!template) return

    this.current = trigger
    const bubble = this.bubbleTarget
    bubble.replaceChildren(template.content.cloneNode(true))
    bubble.hidden = false
    this.place(trigger)
  }

  hide(event) {
    if (event?.type !== "scroll" && event?.relatedTarget && this.current?.contains(event.relatedTarget)) return
    this.current = null
    if (this.hasBubbleTarget) this.bubbleTarget.hidden = true
  }

  place(trigger) {
    const margin = this.constructor.MARGIN
    const bubble = this.bubbleTarget
    const box = trigger.getBoundingClientRect()
    bubble.style.left = "0px"
    bubble.style.top = "0px"
    const { width, height } = bubble.getBoundingClientRect()

    let top = box.top - height - margin
    if (top < margin) top = box.bottom + margin
    top = Math.min(top, window.innerHeight - height - margin)

    let left = box.left + box.width / 2 - width / 2
    left = Math.max(margin, Math.min(left, window.innerWidth - width - margin))

    bubble.style.left = `${Math.round(left)}px`
    bubble.style.top = `${Math.round(Math.max(margin, top))}px`
  }
}
