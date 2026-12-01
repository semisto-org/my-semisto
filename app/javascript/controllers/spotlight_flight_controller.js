import { Controller } from "@hotwired/stimulus"

// #1062 (ISC-962) — LE VOL DE LA MISE EN AVANT.
//
// Au moment où l'on hisse un élément depuis sa page, une graine traverse la barre
// permanente de droite à gauche et se pose sur le PREMIER crumb du fil d'Ariane —
// celui du projet, toujours (`recording_crumbs` le garantit). C'est ce qui fait
// comprendre le geste sans un mot : la chose qu'on lit va s'insérer sur la page
// parente, celle dont le nom est là, à gauche.
//
// Aucune bibliothèque : Web Animations API, deux éléments, un calque `aria-hidden`
// qui se retire tout seul — le registre du dépôt (voir `confetti_controller.js`).
//
// Trois refus tranquilles, jamais une erreur :
//   • `prefers-reduced-motion: reduce` → rien ne joue, le geste reste complet ;
//   • pas de barre permanente sur l'écran (ou pas de crumb) → rien ne joue ;
//   • `element.animate` absent → rien ne joue.
// Dans les trois cas le contrôleur se retire immédiatement du DOM.
export default class extends Controller {
  static values = { duration: { type: Number, default: 620 } }

  connect() {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return this.clear()

    const crumb = document.querySelector('[data-testid="perma-crumbs"] a')
    const bar = document.querySelector('[data-testid="perma-toolbar"]')
    if (!crumb || !bar || typeof this.element.animate !== "function") return this.clear()

    const from = bar.getBoundingClientRect()
    const to = crumb.getBoundingClientRect()
    // Le départ est le bord DROIT de la barre — d'où sort le ··· qu'on vient
    // d'ouvrir ; l'arrivée, le centre du premier crumb.
    this.fly(
      { x: from.right - 28, y: from.top + from.height / 2 },
      { x: to.left + to.width / 2, y: to.top + to.height / 2 }
    )
    this.pulse(crumb)
  }

  disconnect() {
    this.timer && clearTimeout(this.timer)
  }

  fly(from, to) {
    const layer = document.createElement("span")
    layer.className = "tn-spotlight-flight"
    const seed = document.createElement("i")
    seed.className = "tn-spotlight-seed"
    layer.appendChild(seed)
    this.element.appendChild(layer)

    // Une courbe, pas une ligne : la graine monte un peu avant de retomber sur le
    // crumb. Le point médian est calculé, jamais une constante — la distance
    // parcourue change avec la largeur de l'écran.
    const midX = (from.x + to.x) / 2
    const midY = Math.min(from.y, to.y) - 18

    const animation = layer.animate(
      [
        { transform: `translate3d(${from.x}px, ${from.y}px, 0) scale(0.4)`, opacity: 0 },
        { transform: `translate3d(${midX}px, ${midY}px, 0) scale(1)`, opacity: 1, offset: 0.45 },
        { transform: `translate3d(${to.x}px, ${to.y}px, 0) scale(0.5)`, opacity: 0 }
      ],
      { duration: this.durationValue, easing: "cubic-bezier(.22, .68, .3, 1)", fill: "forwards" }
    )
    animation.finished.then(() => this.clear(), () => this.clear())
    // Filet : si `finished` ne se résout jamais (onglet en arrière-plan, animation
    // annulée par une navigation), le calque part quand même.
    this.timer = setTimeout(() => this.clear(), this.durationValue + 400)
  }

  // Le crumb accuse réception : une pulsation courte, sans déplacement — il ne
  // faut pas que le fil d'Ariane bouge sous le curseur.
  pulse(crumb) {
    if (typeof crumb.animate !== "function") return
    crumb.animate(
      [ { transform: "scale(1)" }, { transform: "scale(1.12)" }, { transform: "scale(1)" } ],
      { duration: 420, delay: this.durationValue * 0.7, easing: "cubic-bezier(.2, .9, .3, 1.35)" }
    )
  }

  clear() {
    this.timer && clearTimeout(this.timer)
    this.element.remove()
  }
}
