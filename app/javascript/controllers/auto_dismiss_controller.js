import { Controller } from "@hotwired/stimulus"

// Toast auto-effaçable (éditeur Conception).
//
// La durée est passée par l'appelant : un refus a besoin d'être LU (8 s), une
// confirmation n'a rien à faire attendre (4 s). L'ancien réglage unique de
// 2,6 s effaçait « scène non calée à l'échelle » avant qu'on ait fini la
// phrase. Le survol suspend l'effacement, et la croix ferme tout de suite —
// un message qui s'évapore pendant qu'on le lit ne vaut pas mieux qu'aucun
// message.
export default class extends Controller {
  static values = { delay: { type: Number, default: 4000 } }

  connect() {
    this.arm()
    this.element.addEventListener("mouseenter", this.hold)
    this.element.addEventListener("mouseleave", this.arm)
  }

  disconnect() {
    clearTimeout(this.timer)
    this.element.removeEventListener("mouseenter", this.hold)
    this.element.removeEventListener("mouseleave", this.arm)
  }

  arm = () => {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.element.remove(), this.delayValue)
  }

  hold = () => clearTimeout(this.timer)

  close() {
    clearTimeout(this.timer)
    this.element.remove()
  }
}
