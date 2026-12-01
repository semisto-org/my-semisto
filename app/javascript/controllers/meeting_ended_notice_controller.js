import { Controller } from "@hotwired/stimulus"

// ISC-864/865 (#1024) — « la réunion est terminée, recharge quand tu veux ».
//
// LA RÈGLE, et c'est toute la feature : on PROPOSE, on n'impose jamais. Aucun
// rechargement d'office, aucune minuterie, aucun `confirm()` — sur cette page
// une seule zone de saisie s'enregistre toute seule (« Mes notes », débattue à
// 800 ms par `meeting-notes`) ; l'ajout d'une action, l'ajout d'un point à
// l'ODJ et le commentaire n'ont, eux, AUCUN filet. Recharger sous les doigts
// de quelqu'un, c'est effacer son travail.
//
// LA DÉTECTION D'ÉTAT. La bannière arrive par diffusion Turbo, et une
// diffusion est user-agnostique : elle part une fois pour TOUS les abonnés, y
// compris l'organisateur, dont la page est déjà passée en mode post-réunion
// (son propre POST l'a redirigé) et qui reste abonné au flux. Proposer à
// quelqu'un de recharger une page déjà à jour serait un défaut. On lit donc
// l'ÉTAT DU DOM — le bandeau « réunion en cours » est-il encore là ? — et
// jamais l'identité du lecteur, que le serveur ne connaît pas au moment où il
// rend ce HTML.
//
// L'attribut `hidden` de départ sert exactement ça : sur une page déjà à jour,
// rien n'apparaît, pas même une frame avant retrait. Sur une page encore en
// réunion, on le lève puis on laisse jouer `.t-toast` (transition #22, deux
// rAF de déphasage — sans ce délai, le navigateur n'a aucune peinture
// intermédiaire d'où transitionner). La classe est portée par la BANNIÈRE et
// pas par l'enveloppe : `.t-toast` pose un `transform`, et un ancêtre
// transformé deviendrait le bloc contenant de ses descendants `fixed`.
export default class extends Controller {
  static targets = ["banner", "pill"]
  static values = { runningSelector: String }

  connect() {
    if (!this.#pageStillInMeeting()) {
      this.element.remove()
      return
    }
    this.element.hidden = false
    requestAnimationFrame(() => {
      requestAnimationFrame(() => this.bannerTarget.classList.add("is-open"))
    })
  }

  // « Plus tard » — l'information ne disparaît pas, elle se réduit. Quelqu'un
  // qui finit sa note doit retrouver le geste sans le chercher : la pastille
  // reste au même endroit, et recharge au clic comme le bouton principal.
  later() {
    this.bannerTarget.hidden = true
    this.pillTarget.hidden = false
  }

  // LE SEUL rechargement du fichier, et il est au bout d'un clic — jamais
  // appelé depuis `connect`, jamais armé par un timer.
  reload() {
    window.location.reload()
  }

  #pageStillInMeeting() {
    const selector = this.runningSelectorValue
    return Boolean(selector) && Boolean(document.querySelector(selector))
  }
}
