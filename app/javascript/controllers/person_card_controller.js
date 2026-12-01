import { Controller } from "@hotwired/stimulus"

// LA FICHE D'UNE PERSONNE, EN PANNEAU FLOTTANT (2026-10-06).
//
// Posé UNE fois par le layout, sur un hôte vide. Il écoute tout le document :
// n'importe quel lien `a[data-person-card]` — une @mention dans un message, le
// nom ou l'avatar de l'auteur — ouvre la fiche au lieu de naviguer. Le lien
// reste un vrai lien : sans JavaScript, ou au Cmd/Ctrl-clic, il mène à la fiche
// en page.
//
// Au survol de la souris (2026-10-28, Michael), la fiche s'ouvre sans clic,
// après un court temps d'arrêt — un nom qu'on ne fait que traverser ne
// l'ouvre pas — et se referme quand la souris quitte le nom ET la fiche. Le
// chemin du nom vers la fiche ne la ferme pas : on peut y aller cliquer
// « Envoyer un message ». Un clic l'ÉPINGLE : elle reste alors ouverte
// jusqu'au clic ailleurs ou à Échap, comme avant. Le doigt et le clavier ne
// survolent pas : pour eux, rien ne change.
//
// L'écoute est en phase de CAPTURE : Turbo Drive lit les clics en bulle et
// ignore un clic déjà `defaultPrevented`, si bien que la fiche s'ouvre sans
// que la page parte.
//
// Placement : sous le déclencheur, retournée au-dessus s'il n'y a pas la place,
// contrainte à la fenêtre. Sous 640 px, c'est une feuille posée en bas d'écran
// sur un voile — un panneau ancré à un mot n'a pas de sens au pouce.
export default class extends Controller {
  static MARGE = 8
  static MOBILE = 640
  static DELAI_SURVOL = 350
  static DELAI_SORTIE = 250

  connect() {
    this.surClic = this.surClic.bind(this)
    this.surTouche = this.surTouche.bind(this)
    this.fermer = this.fermer.bind(this)
    this.suivre = this.suivre.bind(this)
    this.surSurvol = this.surSurvol.bind(this)
    this.surSortie = this.surSortie.bind(this)
    document.addEventListener("click", this.surClic, true)
    document.addEventListener("pointerover", this.surSurvol, true)
    document.addEventListener("pointerout", this.surSortie, true)
    document.addEventListener("scroll", this.suivre, true)
    document.addEventListener("keydown", this.surTouche)
    document.addEventListener("turbo:before-visit", this.fermer)
    document.addEventListener("turbo:before-cache", this.fermer)
    window.addEventListener("resize", this.fermer)
  }

  disconnect() {
    document.removeEventListener("click", this.surClic, true)
    document.removeEventListener("pointerover", this.surSurvol, true)
    document.removeEventListener("pointerout", this.surSortie, true)
    document.removeEventListener("scroll", this.suivre, true)
    document.removeEventListener("keydown", this.surTouche)
    document.removeEventListener("turbo:before-visit", this.fermer)
    document.removeEventListener("turbo:before-cache", this.fermer)
    window.removeEventListener("resize", this.fermer)
    this.fermer()
  }

  surClic(event) {
    const ouvert = this.element.firstElementChild
    // Un clic DANS une fiche ouverte au survol l'épingle aussi.
    if (ouvert && ouvert.contains(event.target)) {
      if (this.survol) this.epingler()
      return
    }

    const lien = event.target.closest?.("a[data-person-card]")
    if (!lien) {
      if (ouvert) this.fermer()
      return
    }
    if (event.button > 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

    event.preventDefault()
    event.stopPropagation()
    clearTimeout(this.attente)
    if (this.declencheur === lien) {
      // Ouverte (ou en route) au survol : le clic l'épingle, il ne la ferme pas.
      if (this.survol) return this.epingler()
      if (ouvert) return this.fermer()
    }
    this.ouvrir(lien)
  }

  surSurvol(event) {
    if (event.pointerType !== "mouse" || window.innerWidth < this.constructor.MOBILE) return
    const ouvert = this.element.firstElementChild
    if (ouvert && ouvert.contains(event.target)) return clearTimeout(this.fermeture)

    const lien = event.target.closest?.("a[data-person-card]")
    if (!lien) return
    clearTimeout(this.fermeture)
    if (this.declencheur === lien) return
    clearTimeout(this.attente)
    this.attente = setTimeout(() => {
      if (this.declencheur === lien || (this.declencheur && !this.survol)) return
      this.ouvrir(lien, { survol: true })
    }, this.constructor.DELAI_SURVOL)
  }

  surSortie(event) {
    if (event.pointerType !== "mouse") return
    const ouvert = this.element.firstElementChild
    const lien = event.target.closest?.("a[data-person-card]")
    const depuisFiche = ouvert && ouvert.contains(event.target)
    if (!lien && !depuisFiche) return

    const vers = event.relatedTarget
    if (vers && (lien?.contains(vers) || ouvert?.contains(vers) || this.declencheur?.contains(vers))) return
    clearTimeout(this.attente)
    if (!this.survol) return
    clearTimeout(this.fermeture)
    this.fermeture = setTimeout(() => { if (this.survol) this.fermer() }, this.constructor.DELAI_SORTIE)
  }

  epingler() {
    this.survol = false
    clearTimeout(this.fermeture)
    const carte = this.element.querySelector("[data-testid='person-card']")
    carte?.setAttribute("tabindex", "-1")
    carte?.focus({ preventScroll: true })
  }

  surTouche(event) {
    if (event.key === "Escape" && this.element.firstElementChild) {
      event.preventDefault()
      const retour = this.declencheur
      this.fermer()
      retour?.focus()
    }
  }

  async ouvrir(lien, { survol = false } = {}) {
    this.fermer()
    this.declencheur = lien
    this.survol = survol
    const jeton = (this.jeton = Symbol())
    let html
    try {
      const reponse = await fetch(lien.href, { headers: { "X-Requested-With": "XMLHttpRequest", Accept: "text/html" } })
      if (!reponse.ok) throw new Error(reponse.status)
      html = await reponse.text()
    } catch {
      // Au survol, un échec reste muet : on ne quitte pas la page sans clic.
      if (this.jeton === jeton && !this.survol) window.location.href = lien.href
      return
    }
    if (this.jeton !== jeton) return

    const mobile = window.innerWidth < this.constructor.MOBILE
    const conteneur = document.createElement("div")
    conteneur.dataset.testid = "person-card-popover"
    conteneur.className = mobile
      ? "fixed inset-0 z-[70] flex items-end justify-center bg-loam-950/40 p-3 pb-[max(0.75rem,env(safe-area-inset-bottom))]"
      : "fixed z-[70]"
    conteneur.innerHTML = html
    if (mobile) {
      // Toucher le voile ferme ; la fiche elle-même prend toute la largeur.
      conteneur.addEventListener("click", (e) => { if (e.target === conteneur) this.fermer() })
      conteneur.firstElementChild?.classList.add("!w-full", "max-w-sm")
    }
    this.element.replaceChildren(conteneur)
    if (!mobile) this.placer(conteneur, lien)

    // Au survol, le focus reste où il est : on ne fait que regarder.
    if (!this.survol) this.epingler()
  }

  placer(conteneur, lien) {
    const m = this.constructor.MARGE
    const ancre = lien.getBoundingClientRect()
    const boite = conteneur.getBoundingClientRect()
    const dessous = ancre.bottom + m + boite.height <= window.innerHeight - m
    const dessus = ancre.top - m - boite.height >= m
    let haut = dessous || !dessus ? ancre.bottom + m : ancre.top - m - boite.height
    let gauche = ancre.left
    // Ni dessous ni dessus : à côté du nom plutôt que par-dessus, pour que la
    // souris qui l'a ouverte ne se retrouve pas sous la fiche.
    if (!dessous && !dessus && ancre.right + m + boite.width <= window.innerWidth - m) {
      gauche = ancre.right + m
      haut = ancre.top + ancre.height / 2 - boite.height / 2
    }
    haut = Math.max(m, Math.min(haut, window.innerHeight - m - boite.height))
    gauche = Math.max(m, Math.min(gauche, window.innerWidth - m - boite.width))
    conteneur.style.top = `${haut}px`
    conteneur.style.left = `${gauche}px`
  }

  // Tant qu'elle est ouverte, la fiche suit son déclencheur quand le fil défile
  // (un message qui arrive fait bouger la conversation sous elle).
  suivre() {
    const conteneur = this.element.firstElementChild
    if (!conteneur || !this.declencheur || conteneur.classList.contains("inset-0")) return
    cancelAnimationFrame(this.image)
    this.image = requestAnimationFrame(() => {
      if (this.declencheur?.isConnected) this.placer(conteneur, this.declencheur)
      else this.fermer()
    })
  }

  fermer() {
    clearTimeout(this.attente)
    clearTimeout(this.fermeture)
    this.jeton = null
    this.declencheur = null
    this.survol = false
    this.element.replaceChildren()
  }
}
