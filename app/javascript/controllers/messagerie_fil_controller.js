import { Controller } from "@hotwired/stimulus"

// Le fil COMPACT de la Messagerie (2026-10-05), comme Slack : une ligne écrite
// par la même personne moins de cinq minutes après la précédente perd son
// avatar et son nom — on lit un paragraphe, pas une pile de cartes.
//
// Le calcul vit côté client parce que le fil reçoit des lignes par diffusion
// Turbo, rendues sans savoir ce qu'il y a au-dessus d'elles. Le fil est en
// `column-reverse` : le message affiché AU-DESSUS d'une ligne est son frère
// SUIVANT dans le DOM. Un en-tête de jour ou un trait « nouveaux » entre les
// deux casse la suite, ce qui est voulu.
const FENETRE_MS = 5 * 60 * 1000
const SEUIL_BAS_PX = 120

export default class extends Controller {
  // Posé sur l'enveloppe du panneau : le fil lui-même (`#campfire_lines`,
  // `#ping_messages`) appartient aux partiels partagés avec les écrans d'outil.
  connect() {
    this.fil = this.element.querySelector("#campfire_lines, #ping_messages")
    if (!this.fil) return
    this.marquer()
    this.enBas = true
    this.surDefilement = () => { this.enBas = Math.abs(this.fil.scrollTop) < SEUIL_BAS_PX }
    this.fil.addEventListener("scroll", this.surDefilement, { passive: true })
    this.observateur = new MutationObserver((mutations) => {
      this.marquer()
      this.suivre(mutations)
    })
    this.observateur.observe(this.fil, { childList: true })
    // Les lignes plus anciennes arrivent dans un cadre (2026-11-16).
    this.surCadre = () => this.marquer()
    this.fil.addEventListener("turbo:frame-load", this.surCadre)
  }

  disconnect() {
    this.observateur?.disconnect()
    this.fil?.removeEventListener("scroll", this.surDefilement)
    this.fil?.removeEventListener("turbo:frame-load", this.surCadre)
  }

  // Michael, 2026-10-05 : « quand Mohammad m'écrit et que je suis déjà sur la
  // conversation, la vue ne scrolle pas ». Le fil est en `column-reverse`, où
  // le bas vaut `scrollTop = 0` : Chrome y garde l'ancrage tout seul quand une
  // ligne arrive, Safari non (il n'implémente pas l'ancrage de défilement). On
  // ne s'en remet donc pas au navigateur : si l'on était en bas — ou si la
  // ligne est la nôtre —, on y retourne. Qui remonte lire l'historique n'est
  // jamais arraché à sa lecture.
  suivre(mutations) {
    const arrivees = mutations.flatMap((m) => Array.from(m.addedNodes))
      .filter((n) => n.nodeType === Node.ELEMENT_NODE && n === this.fil.firstElementChild)
    if (arrivees.length === 0) return
    const mienne = arrivees.some((n) => n.dataset?.auteur && n.dataset.auteur === document.body.dataset.keyboardMeValue)
    if (this.enBas || mienne) {
      this.fil.scrollTop = 0
      this.enBas = true
    }
  }

  // Les lignes d'une page plus ancienne (`messagerie/older`) vivent dans un
  // cadre en haut du fil : elles continuent la suite du fil, dans l'ordre du DOM.
  marquer() {
    const suite = Array.from(this.fil.querySelectorAll(":scope > *, [data-messagerie-older-lines] > *"))
      .filter((el) => el.tagName !== "TURBO-FRAME")
    suite.forEach((ligne, i) => {
      if (!ligne.dataset.auteur) return
      const dessus = suite[i + 1]
      const enSuite = dessus?.dataset?.auteur &&
        dessus.dataset.auteur === ligne.dataset.auteur &&
        Math.abs(Number(ligne.dataset.at) - Number(dessus.dataset.at)) < FENETRE_MS
      ligne.classList.toggle("tn-suite", Boolean(enSuite))
    })
  }
}
