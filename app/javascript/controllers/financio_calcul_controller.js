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
  static targets = [ "bulle", "details" ]
  static MARGE = 8
  static ECART = 6

  connect() {
    // Au défilement, la bulle fixe ne suivrait plus son montant : on la
    // retire — mais seulement si le montant a VRAIMENT bougé. Une page émet
    // des événements `scroll` sans rien déplacer (un conteneur voisin, un
    // défilement restauré au chargement), et la bulle disparaissait alors
    // sous le pointeur, sans raison visible.
    this.fermer = () => {
      const r = this.element.querySelector("summary").getBoundingClientRect()
      if (!this.repere || Math.abs(r.top - this.repere.top) > 1 || Math.abs(r.left - this.repere.left) > 1) this.cacher()
    }
    this.ouvert = () => {
      this.cacher()
      if (this.detailsTarget.open) requestAnimationFrame(() => this.#devoiler())
    }
    this.detailsTarget.addEventListener("toggle", this.ouvert)
  }

  disconnect() {
    this.detailsTarget.removeEventListener("toggle", this.ouvert)
    document.removeEventListener("scroll", this.fermer, true)
  }

  montrer() {
    if (this.detailsTarget.open || !this.hasBulleTarget) return
    const bulle = this.bulleTarget
    const montant = this.element.querySelector("summary").getBoundingClientRect()
    this.repere = { top: montant.top, left: montant.left }
    bulle.style.left = "0px"
    bulle.style.top = "0px"
    bulle.hidden = false
    const b = bulle.getBoundingClientRect()
    const { MARGE, ECART } = this.constructor
    const largeur = document.documentElement.clientWidth
    const hauteur = document.documentElement.clientHeight

    // Alignée sur le bord du montant le plus proche du centre de l'écran :
    // un montant en bout de ligne garde sa bulle dans la page.
    let gauche = montant.left + b.width > largeur - MARGE ? montant.right - b.width : montant.left
    gauche = Math.min(Math.max(gauche, MARGE), largeur - MARGE - b.width)
    let haut = montant.bottom + ECART
    if (haut + b.height > hauteur - MARGE) haut = Math.max(MARGE, montant.top - ECART - b.height)

    bulle.style.left = `${Math.round(gauche)}px`
    bulle.style.top = `${Math.round(haut)}px`
    document.addEventListener("scroll", this.fermer, true)
  }

  // Le grand panneau d'un montant bas dans la page s'ouvrait SOUS la My Bar
  // (fixe, en bas de l'écran) : on fait défiler juste ce qu'il faut pour le
  // montrer en entier. Sa marge de défilement (`scroll-mb-24`) laisse la
  // place de la barre ; un panneau déjà visible ne fait rien bouger.
  #devoiler() {
    const panneau = this.detailsTarget.querySelector(":scope > summary + *")
    if (panneau && getComputedStyle(panneau).position === "absolute") panneau.scrollIntoView({ block: "nearest" })
  }

  cacher() {
    if (!this.hasBulleTarget) return
    this.bulleTarget.hidden = true
    document.removeEventListener("scroll", this.fermer, true)
  }
}
