import { Controller } from "@hotwired/stimulus"

// La Messagerie EN PANNEAU, côté page (Michael, 2026-10-07) : le bouton Pings de
// la My Bar ouvre la Messagerie dans un cadre par-dessus la page courante, et le
// même bouton la referme — on retrouve la page exactement où on l'avait laissée.
//
// Le bouton reste un lien vers `/messaging` : seul le clic SIMPLE est pris ici.
// ⌘-clic, clic molette, et le bouton sur la pleine page de la Messagerie
// elle-même gardent leur comportement de lien.
//
// Le cadre se charge au PREMIER clic, pas avant : une page qu'on n'ouvre jamais
// n'a pas à payer une seconde application en arrière-plan. Ensuite il reste en
// vie, panneau fermé ou pas, jusqu'à la prochaine visite de la page.
//
// EN GRAND ou SUR LE CÔTÉ (Michael, 2026-10-27) : « pouvoir passer à un mode
// qui permet d'avoir la messagerie flottante sur le côté », pour discuter de ce
// qu'on regarde. Le choix est retenu sur l'appareil (localStorage). Sur le
// côté, la page reste vivante : Échap ne referme plus (il appartient à la
// page), et une visite ne referme pas — le panneau se rouvre sur la page
// suivante, au canal où on l'avait laissé (sessionStorage, le temps de l'onglet).
const CLE_MODE = "tn:messagerie-panneau:mode"
const CLE_REPRISE = "tn:messagerie-panneau:reprise"
const LARGE = "(min-width: 768px)"

function lire(stockage, cle) {
  try { return window[stockage].getItem(cle) } catch (e) { return null }
}
function ecrire(stockage, cle, valeur) {
  try { valeur === null ? window[stockage].removeItem(cle) : window[stockage].setItem(cle, valeur) } catch (e) { /* stockage refusé */ }
}

export default class extends Controller {
  static targets = ["cadre"]
  static values = { url: String, nouveau: String }

  connect() {
    this.surClic = (event) => this.clicSurLeBouton(event)
    this.surTouche = (event) => { if (event.key === "Escape" && this.ouvert && !this.surLeCote) this.fermer() }
    // Un lien sorti du cadre : en grand, on rend la page ; sur le côté, le
    // panneau suit la visite qui vient.
    this.surFermeture = () => { if (!this.surLeCote) this.fermer() }
    // Une visite de la page du dessous (un lien sorti du cadre, l'en-tête) la
    // remet au premier plan — sauf sur le côté, où le panneau la suit.
    this.surVisite = () => {
      if (this.ouvert && this.surLeCote) this.retenirPourLaPageSuivante()
      this.fermer({ rendreLeFocus: false })
    }
    this.surChargement = () => this.reprendre()
    // L'instantané que Turbo garde pour « Précédent » ne doit pas emporter un
    // cadre chargé : restauré, il repartirait charger la Messagerie en douce.
    this.avantCache = () => {
      this.fermer({ rendreLeFocus: false })
      this.cadreTarget.removeAttribute("src")
    }

    document.addEventListener("click", this.surClic, true)
    document.addEventListener("keydown", this.surTouche)
    window.addEventListener("messagerie-panneau:fermer", this.surFermeture)
    document.addEventListener("turbo:visit", this.surVisite)
    document.addEventListener("turbo:before-cache", this.avantCache)
    document.addEventListener("turbo:load", this.surChargement)
    this.element.dataset.mode = lire("localStorage", CLE_MODE) === "cote" ? "cote" : "grand"
    this.mesurer()
    this.reprendre()
  }

  disconnect() {
    document.removeEventListener("click", this.surClic, true)
    document.removeEventListener("keydown", this.surTouche)
    window.removeEventListener("messagerie-panneau:fermer", this.surFermeture)
    document.removeEventListener("turbo:visit", this.surVisite)
    document.removeEventListener("turbo:before-cache", this.avantCache)
    document.removeEventListener("turbo:load", this.surChargement)
    this.observateur?.disconnect()
  }

  get surLeCote() {
    return this.element.dataset.mode === "cote" && window.matchMedia(LARGE).matches
  }

  mettreSurLeCote() { this.changerDeMode("cote") }

  agrandir() { this.changerDeMode("grand") }

  changerDeMode(mode) {
    this.element.dataset.mode = mode
    ecrire("localStorage", CLE_MODE, mode)
  }

  // Le canal ouvert dans le cadre, pour le rouvrir sur la page suivante. Le
  // cadre n'écrit que des `replaceState` : son adresse EST le canal courant.
  retenirPourLaPageSuivante() {
    let url = this.urlValue
    try {
      const ici = new URL(this.cadreTarget.contentWindow.location.href)
      if (ici.origin === window.location.origin && ici.pathname.startsWith("/messaging")) {
        ici.searchParams.delete("nouveau")
        ici.searchParams.set("panneau", "1")
        url = ici.pathname + ici.search
      }
    } catch (e) { /* cadre pas encore chargé : la Messagerie d'entrée */ }
    ecrire("sessionStorage", CLE_REPRISE, url)
  }

  reprendre() {
    const url = lire("sessionStorage", CLE_REPRISE)
    if (!url) return
    ecrire("sessionStorage", CLE_REPRISE, null)
    if (this.ouvert || !this.surLeCote || document.querySelector("[data-testid='messagerie']")) return

    this.ouvrir({ prendreLeFocus: false, url })
  }

  get ouvert() {
    return !this.element.hidden
  }

  get bouton() {
    return document.getElementById("my_bar_pings")
  }

  clicSurLeBouton(event) {
    const bouton = event.target.closest?.("#my_bar_pings")
    if (!bouton) {
      // Un autre onglet de la My Bar (tâches, notes, heures) s'ouvre AU-DESSUS
      // d'elle, donc derrière le panneau : on rend la page.
      if (this.ouvert && event.target.closest?.(".tn-my-bar")) this.fermer({ rendreLeFocus: false })
      return
    }
    if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
    // Sur la pleine page de la Messagerie, le panneau ferait doublon.
    if (!this.ouvert && document.querySelector("[data-testid='messagerie']")) return

    event.preventDefault()
    event.stopPropagation()
    this.ouvert ? this.fermer() : this.ouvrir()
  }

  // `url` : la reprise sur une nouvelle page, au canal retenu.
  ouvrir({ prendreLeFocus = true, url = null } = {}) {
    const cadre = this.cadreTarget
    const nonLus = parseInt(this.bouton?.dataset.nonLus || "0", 10)

    if (!cadre.getAttribute("src")) {
      this.element.dataset.chargement = ""
      cadre.setAttribute("src", url || this.urlValue)
    } else if (!url && nonLus > 0) {
      // Du nouveau depuis la dernière fois : comme le bouton en pleine page, on
      // y mène tout droit s'il n'y en a qu'à un endroit.
      this.visiterDansLeCadre(this.nouveauValue)
    }

    this.element.hidden = false
    this.element.dataset.ouvert = ""
    this.bouton?.setAttribute("aria-expanded", "true")
    this.mesurer()
    this.signalerAuCadre(true)
    if (prendreLeFocus) requestAnimationFrame(() => cadre.focus())
  }

  // Le cadre a fini de charger : la silhouette dessinée sous lui s'en va.
  charge() {
    delete this.element.dataset.chargement
  }

  fermer({ rendreLeFocus = true } = {}) {
    if (!this.ouvert) return

    this.element.hidden = true
    delete this.element.dataset.ouvert
    this.bouton?.setAttribute("aria-expanded", "false")
    this.signalerAuCadre(false)
    if (rendreLeFocus) this.bouton?.focus()
  }

  visiterDansLeCadre(url) {
    try {
      const fenetre = this.cadreTarget.contentWindow
      if (fenetre?.Turbo) return fenetre.Turbo.visit(url)
    } catch (e) { /* cadre pas encore prêt : on recharge */ }
    this.element.dataset.chargement = ""
    this.cadreTarget.setAttribute("src", this.urlValue)
  }

  // Panneau fermé, le cadre continue de recevoir les messages en direct — mais
  // personne ne les lit : `campfire_read_controller` ne doit pas les marquer
  // lus, sinon la boule rouge de la My Bar ne s'allumerait jamais. Le cadre
  // lit ce repère comme il lit `document.visibilityState`, et la réouverture
  // rejoue l'événement pour rattraper ce qui est arrivé entre-temps.
  signalerAuCadre(visible) {
    try {
      const doc = this.cadreTarget.contentDocument
      if (!doc) return
      doc.documentElement.toggleAttribute("data-panneau-ferme", !visible)
      doc.dispatchEvent(new Event("visibilitychange"))
    } catch (e) { /* cadre pas encore chargé */ }
  }

  // Le panneau s'arrête au bord haut de la My Bar, dont la hauteur varie
  // (inset du téléphone) : on la mesure, comme `messagerie_cadre_controller`.
  mesurer() {
    const barre = document.querySelector(".tn-my-bar")
    if (!barre) return
    const poser = () => {
      const hauteur = Math.round(barre.getBoundingClientRect().height)
      if (hauteur > 0) document.documentElement.style.setProperty("--tn-my-bar-h", `${hauteur}px`)
    }
    poser()
    if (!this.observateur) {
      this.observateur = new ResizeObserver(poser)
      this.observateur.observe(barre)
    }
  }
}
