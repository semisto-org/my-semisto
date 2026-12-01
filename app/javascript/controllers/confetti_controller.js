import { Controller } from "@hotwired/stimulus"

// Confettis botaniques — le moment de célébration d'un paiement reçu (page publique
// /pay/:token). Aucune bibliothèque : le contrôleur SÈME des pièces (graines,
// feuilles, brins) dans un calque fixe non interactif, l'animation est 100 % CSS
// (.tn-confetti-* dans application.css, hors @layer), puis le calque se retire seul.
//
// Registre volontairement botanique, pas « fête foraine » : palette Humus & Prune,
// formes de graine/feuille, chute lente avec dérive latérale. C'est Semisto qui
// applaudit, pas un casino.
//
// Accessibilité : `prefers-reduced-motion: reduce` → AUCUNE pièce n'est semée, et le
// calque est `aria-hidden` (décor pur, l'information reste dans le texte de la carte).
export default class extends Controller {
  static values = { count: { type: Number, default: 36 } }

  // Palette des pièces — verts de feuillage, or d'humus, prune de marque, lichen,
  // mangue (pôle pépinière). Pondérée vers le végétal.
  static PALETTE = [
    "var(--color-feuille-400)", "var(--color-feuille-500)", "var(--color-feuille-300)",
    "var(--color-humus-300)", "var(--color-humus-400)",
    "var(--color-brand-400)", "var(--color-brand-300)",
    "var(--color-lichen-400)", "var(--color-pole-nursery)"
  ]

  static SHAPES = [ "tn-confetti-leaf", "tn-confetti-seed", "tn-confetti-sliver" ]

  connect() {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return

    this.layer = document.createElement("div")
    this.layer.className = "tn-confetti"
    this.layer.setAttribute("aria-hidden", "true")

    let last = 0
    for (let i = 0; i < this.countValue; i++) {
      const delay = this.rand(0, 900)                 // ms — semis étalé, pas un bloc
      const duration = this.rand(2600, 4200)          // ms — chute lente (feuille morte)
      last = Math.max(last, delay + duration)
      this.layer.appendChild(this.piece(i, delay, duration))
    }

    this.element.appendChild(this.layer)
    // Le calque disparaît de lui-même : rien ne traîne dans le DOM après la fête.
    this.timer = setTimeout(() => this.clear(), last + 200)
  }

  disconnect() {
    clearTimeout(this.timer)
    this.clear()
  }

  clear() {
    this.layer?.remove()
    this.layer = null
  }

  piece(index, delay, duration) {
    const wrap = document.createElement("span")
    wrap.className = "tn-confetti-piece"
    wrap.style.left = `${this.rand(0, 100)}%`
    wrap.style.setProperty("--delay", `${delay}ms`)
    wrap.style.setProperty("--dur", `${duration}ms`)
    // Dérive latérale : la pièce part d'un côté puis revient — jamais une ligne droite.
    wrap.style.setProperty("--sway", `${this.rand(-70, 70)}px`)

    const shape = document.createElement("i")
    const kind = this.constructor.SHAPES[index % this.constructor.SHAPES.length]
    shape.className = `tn-confetti-shape ${kind}`
    shape.style.setProperty("--c", this.constructor.PALETTE[this.rand(0, this.constructor.PALETTE.length - 1)])
    shape.style.setProperty("--spin", `${this.rand(360, 1080) * (index % 2 ? 1 : -1)}deg`)
    shape.style.setProperty("--scale", (this.rand(70, 130) / 100).toString())

    wrap.appendChild(shape)
    return wrap
  }

  rand(min, max) {
    return Math.floor(Math.random() * (max - min + 1)) + min
  }
}
