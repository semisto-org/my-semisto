import { Controller } from "@hotwired/stimulus"

// 2026-11-01 (Michael) : l'infobulle d'un texte TRONQUÉ (libellé d'une dépense ou
// d'une recette, nom du client) : au survol ou au focus, le texte entier dans une
// bulle. Rien ne s'affiche quand le texte tient dans sa colonne.
//
// La bulle est `fixed` et vit dans <body> : les listes défilent dans un cadre
// `overflow-x-auto`, qui rognerait une bulle `absolute` posée dans la cellule
// (c'est pourquoi `.tn-tip`, en CSS seul, ne convient pas ici). Une seule bulle
// pour toute la page.
let bulle = null

function laBulle() {
  if (bulle?.isConnected) return bulle
  bulle = document.createElement("div")
  bulle.className = "tn-infobulle"
  bulle.setAttribute("role", "tooltip")
  bulle.dataset.testid = "infobulle"
  bulle.hidden = true
  document.body.appendChild(bulle)
  return bulle
}

export default class extends Controller {
  disconnect() { this.cacher() }

  montrer() {
    const el = this.element
    if (el.scrollWidth <= el.clientWidth) return
    const texte = el.textContent.trim()
    if (!texte) return
    const b = laBulle()
    b.textContent = texte
    b.hidden = false
    const bord = el.getBoundingClientRect()
    const largeur = b.offsetWidth
    const gauche = Math.max(8, Math.min(bord.left, window.innerWidth - largeur - 8))
    b.style.left = `${gauche}px`
    // Au-dessus du texte ; dessous s'il n'y a pas la place (première rangée).
    const haut = bord.top - b.offsetHeight - 6
    b.style.top = `${haut >= 8 ? haut : bord.bottom + 6}px`
    this.ouverte = true
  }

  cacher() {
    if (!this.ouverte) return
    this.ouverte = false
    if (bulle) bulle.hidden = true
  }
}
