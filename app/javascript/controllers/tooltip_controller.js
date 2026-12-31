import { Controller } from "@hotwired/stimulus"

// 2026-11-01 (Michael) : l'infobulle d'un texte TRONQUÉ (libellé d'une dépense ou
// d'une recette, nom du client) : au survol ou au focus, le texte entier dans une
// bulle. Rien ne s'affiche quand le texte tient dans sa colonne.
//
// La bulle est `fixed` et vit dans <body> : les listes défilent dans un cadre
// `overflow-x-auto`, qui rognerait une bulle `absolute` posée dans la cellule
// (c'est pourquoi `.tn-tip`, en CSS seul, ne convient pas ici). Une seule bulle
// pour toute la page.
let bubble = null

function theBubble() {
  if (bubble?.isConnected) return bubble
  bubble = document.createElement("div")
  bubble.className = "tn-tooltip"
  bubble.setAttribute("role", "tooltip")
  bubble.dataset.testid = "infobulle"
  bubble.hidden = true
  document.body.appendChild(bubble)
  return bubble
}

export default class extends Controller {
  disconnect() { this.hide() }

  show() {
    const el = this.element
    if (el.scrollWidth <= el.clientWidth) return
    const text = el.textContent.trim()
    if (!text) return
    const b = theBubble()
    b.textContent = text
    b.hidden = false
    const edge = el.getBoundingClientRect()
    const width = b.offsetWidth
    const left = Math.max(8, Math.min(edge.left, window.innerWidth - width - 8))
    b.style.left = `${left}px`
    // Au-dessus du texte ; dessous s'il n'y a pas la place (première rangée).
    const top = edge.top - b.offsetHeight - 6
    b.style.top = `${top >= 8 ? top : edge.bottom + 6}px`
    this.open = true
  }

  hide() {
    if (!this.open) return
    this.open = false
    if (bubble) bubble.hidden = true
  }
}
