import { Controller } from "@hotwired/stimulus"

// Reveal — entrée en cascade douce (progressive enhancement, principe Hotwire #14).
//
// Sans JavaScript : rien n'est masqué en HTML/CSS, tout le contenu est visible.
// Avec JavaScript : chaque `item` monte et s'estompe à l'apparition, légèrement
// décalé, via les tokens de motion du design system (--duration-enter / --easing-spring).
// Respecte `prefers-reduced-motion` : aucune animation dans ce cas. Les styles inline
// sont nettoyés à la fin pour ne pas gêner les transitions de survol (.tn-card).
export default class extends Controller {
  static targets = ["item"]
  static values = {
    stagger: { type: Number, default: 55 }, // ms entre deux cartes
    max: { type: Number, default: 10 }       // plafond de décalage (au-delà, entrée groupée)
  }

  connect() {
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    const items = this.itemTargets
    if (reduce || items.length === 0) return

    // État initial (posé de façon synchrone, avant le premier paint).
    for (const el of items) {
      el.style.opacity = "0"
      el.style.transform = "translateY(10px)"
      el.style.willChange = "opacity, transform"
    }

    requestAnimationFrame(() => {
      items.forEach((el, i) => {
        const delay = Math.min(i, this.maxValue) * this.staggerValue
        el.style.transition =
          "opacity var(--duration-enter, 240ms) var(--easing-spring, ease)," +
          "transform var(--duration-enter, 240ms) var(--easing-spring, ease)"
        el.style.transitionDelay = `${delay}ms`
        el.style.opacity = "1"
        el.style.transform = "translateY(0)"
      })
    })

    // Nettoyage : rend la main au CSS (survol, etc.) une fois l'entrée terminée.
    const total = Math.min(items.length, this.maxValue) * this.staggerValue + 400
    this.cleanupTimer = setTimeout(() => this.#clear(items), total)
  }

  disconnect() {
    if (this.cleanupTimer) clearTimeout(this.cleanupTimer)
  }

  #clear(items) {
    for (const el of items) {
      el.style.transition = ""
      el.style.transitionDelay = ""
      el.style.willChange = ""
      el.style.opacity = ""
      el.style.transform = ""
    }
  }
}
