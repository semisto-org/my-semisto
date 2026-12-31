import { Controller } from "@hotwired/stimulus"

// #868 — Colle un fil qui défile à son DERNIER message.
//
// La page pleine d'un ping et le salon d'un projet n'en ont pas besoin : leur
// fil est en `flex-direction: column-reverse`, où le navigateur ancre le
// défilement en bas tout seul (c'est la raison mesurée de ce choix, cf. les
// commentaires de `campfires/show`). Le panneau de la sidebar, lui, rend ses
// messages dans l'ordre naturel — sans ce contrôleur, un message reçu en temps
// réel s'ajoute HORS du champ visible dès que le fil a été défilé.
//
// On ne colle QUE si l'on était déjà en bas : quelqu'un qui remonte lire un
// message ancien ne doit pas être ramené de force à chaque arrivée. Le seuil de
// 40 px absorbe les hauteurs de ligne fractionnaires du zoom navigateur.
const THRESHOLD = 40

export default class extends Controller {
  connect() {
    this.stuck = true
    this.onScroll = () => { this.stuck = this.atBottom() }
    this.element.addEventListener("scroll", this.onScroll, { passive: true })

    this.observer = new MutationObserver(() => { if (this.stuck) this.downward() })
    this.observer.observe(this.element, { childList: true })

    this.downward()
  }

  disconnect() {
    this.element.removeEventListener("scroll", this.onScroll)
    this.observer?.disconnect()
  }

  atBottom() {
    const el = this.element
    return el.scrollHeight - el.scrollTop - el.clientHeight <= THRESHOLD
  }

  downward() {
    this.element.scrollTop = this.element.scrollHeight
  }
}
