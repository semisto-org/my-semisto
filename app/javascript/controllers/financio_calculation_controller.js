import { Controller } from "@hotwired/stimulus"

// « D'OÙ VIENT CE CHIFFRE ? » — LA BULLE AU SURVOL D'UN MONTANT DES FINANCES.
//
// Le montant est le `<summary>` d'un `<details>` : le clic ouvre le grand
// panneau (comportement natif + contrôleur `popover`, qui le referme au clic
// extérieur et à Échap). Ce contrôleur-ci, posé sur l'enveloppe, ne fait que
// la petite bulle du survol (sœur du `<details>` : fermé, il ne rend que son
// `<summary>`), et une chose que le CSS ne sait pas faire : la poser en
// `position: fixed`, à côté du montant. Les tableaux des Finances défilent
// en largeur (`overflow-x-auto`), et un conteneur qui défile rogne aussi en
// hauteur : une bulle en `absolute` sous la dernière ligne d'un tableau était
// coupée net. En `fixed`, elle sort du conteneur.
export default class extends Controller {
  static targets = [ "bubble", "details" ]
  static EDGE_MARGIN = 8
  static GAP = 6

  connect() {
    // Au défilement, la bulle fixe ne suivrait plus son montant : on la
    // retire — mais seulement si le montant a VRAIMENT bougé. Une page émet
    // des événements `scroll` sans rien déplacer (un conteneur voisin, un
    // défilement restauré au chargement), et la bulle disparaissait alors
    // sous le pointeur, sans raison visible.
    this.close = () => {
      const r = this.element.querySelector("summary").getBoundingClientRect()
      if (!this.marker || Math.abs(r.top - this.marker.top) > 1 || Math.abs(r.left - this.marker.left) > 1) this.hide()
    }
    this.open = () => {
      this.hide()
      if (this.detailsTarget.open) requestAnimationFrame(() => this.#unveil())
    }
    this.detailsTarget.addEventListener("toggle", this.open)
  }

  disconnect() {
    this.detailsTarget.removeEventListener("toggle", this.open)
    document.removeEventListener("scroll", this.close, true)
  }

  show() {
    if (this.detailsTarget.open || !this.hasBubbleTarget) return
    const bubble = this.bubbleTarget
    const amount = this.element.querySelector("summary").getBoundingClientRect()
    this.marker = { top: amount.top, left: amount.left }
    bubble.style.left = "0px"
    bubble.style.top = "0px"
    bubble.hidden = false
    const b = bubble.getBoundingClientRect()
    const { EDGE_MARGIN, GAP } = this.constructor
    const width = document.documentElement.clientWidth
    const height = document.documentElement.clientHeight

    // Alignée sur le bord du montant le plus proche du centre de l'écran :
    // un montant en bout de ligne garde sa bulle dans la page.
    let left = amount.left + b.width > width - EDGE_MARGIN ? amount.right - b.width : amount.left
    left = Math.min(Math.max(left, EDGE_MARGIN), width - EDGE_MARGIN - b.width)
    let top = amount.bottom + GAP
    if (top + b.height > height - EDGE_MARGIN) top = Math.max(EDGE_MARGIN, amount.top - GAP - b.height)

    bubble.style.left = `${Math.round(left)}px`
    bubble.style.top = `${Math.round(top)}px`
    document.addEventListener("scroll", this.close, true)
  }

  // Le grand panneau d'un montant bas dans la page s'ouvrait SOUS la My Bar
  // (fixe, en bas de l'écran) : on fait défiler juste ce qu'il faut pour le
  // montrer en entier. Sa marge de défilement (`scroll-mb-24`) laisse la
  // place de la barre ; un panneau déjà visible ne fait rien bouger.
  #unveil() {
    const panel = this.detailsTarget.querySelector(":scope > summary + *")
    if (panel && getComputedStyle(panel).position === "absolute") panel.scrollIntoView({ block: "nearest" })
  }

  hide() {
    if (!this.hasBubbleTarget) return
    this.bubbleTarget.hidden = true
    document.removeEventListener("scroll", this.close, true)
  }
}
