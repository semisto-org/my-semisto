import { Controller } from "@hotwired/stimulus"

// Anchor — amène à l'écran l'élément visé par le fragment de l'URL, et le signale
// brièvement (#576).
//
// Sert le lien produit par « Copier le lien » du ··· d'une ligne de chat :
// `/campfires/12#campfire_line_42`. Sans ce contrôleur, on arrive bien sur la
// page mais pas sur le message — dans une conversation de six mois, l'ancre ne
// vaut que si elle DÉSIGNE quelque chose à l'œil.
//
// Pourquoi du JS et pas une règle CSS `:target`, qui serait plus courte :
//   1. le fil du salon est un conteneur `overflow-y-auto` en `column-reverse`
//      (le mécanisme d'ancrage relevé chez Basecamp) — le défilement natif par
//      fragment y est au mieux inégal, et Turbo restaure sa propre position ;
//   2. une visite Turbo change l'URL par `pushState`, qui ne met PAS `:target`
//      à jour. Un lien cliqué dans l'app ne signalerait donc rien.
//
// Locals attendus sur l'élément : `data-anchor-flash-class` (la classe d'état,
// posée puis retirée), `data-anchor-duration-value` (optionnel, ms).
export default class extends Controller {
  static classes = ["flash"]
  static values = { duration: { type: Number, default: 2200 } }

  connect() {
    this.reveal()
    this.onHashChange = () => this.reveal()
    window.addEventListener("hashchange", this.onHashChange)
    // La Messagerie charge les lignes plus anciennes après coup (2026-11-16) :
    // la ligne visée peut n'arriver qu'avec elles.
    this.onFrameLoad = () => { if (!this.revealed) this.reveal() }
    this.element.addEventListener("turbo:frame-load", this.onFrameLoad)
  }

  disconnect() {
    window.removeEventListener("hashchange", this.onHashChange)
    this.element.removeEventListener("turbo:frame-load", this.onFrameLoad)
    if (this.timer) clearTimeout(this.timer)
  }

  reveal() {
    const id = window.location.hash.slice(1)
    if (!id) return

    // Cherché DANS le fil, pas dans la page : une ancre qui ne désigne pas une
    // ligne de cette conversation ne doit rien déclencher.
    const target = this.element.querySelector(`#${CSS.escape(id)}`)
    if (!target) return

    this.revealed = true
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    target.scrollIntoView({ block: "center", behavior: reduce ? "auto" : "smooth" })
    if (!this.hasFlashClass) return

    // Le signal se retire tout seul : un surlignage permanent survivrait à la
    // lecture et finirait par désigner le mauvais message.
    target.classList.add(this.flashClass)
    if (this.timer) clearTimeout(this.timer)
    this.timer = setTimeout(() => target.classList.remove(this.flashClass), this.durationValue)
  }
}
