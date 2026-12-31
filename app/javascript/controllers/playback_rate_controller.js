import { Controller } from "@hotwired/stimulus"

// #1260 (ISC-1307/1308) — LA VITESSE DE LECTURE d'un média de Docs & Files.
//
// Trois boutons, ×1 / ×1,5 / ×2, qui posent `playbackRate` sur l'élément
// vivant : la lecture ne s'interrompt pas, elle change d'allure. C'est la
// propriété faite pour ça — la remplacer par un rechargement de source
// couperait le son au milieu d'une phrase.
//
// UNE SEULE CLÉ POUR TOUTE L'APP. Celui qui écoute des notes vocales à ×2 les
// écoute toutes à ×2 : une clé par fichier obligerait à recliquer à chaque
// fichier, ce qui est exactement le geste qu'on cherche à supprimer.
//
// `localStorage` est TOUJOURS sous `try/catch` : en navigation privée (Safari
// historique) et sous certaines politiques de cookies, le simple accès jette —
// et un throw au `connect()` tuerait le contrôleur, donc la barre, sur un
// détail qui ne regarde pas l'utilisateur.
//
// Sans JavaScript, rien de tout ceci n'existe et c'est voulu : la barre arrive
// `hidden` du serveur et n'est révélée qu'ici. Le `<audio controls>` natif,
// lui, est rendu par le serveur — on écoute le fichier quoi qu'il arrive.
const KEY = "terranova:playback-rate"
const RATES = [ 1, 1.5, 2 ]
const DEFAULT = 1

export default class extends Controller {
  static targets = [ "media", "button", "bar" ]

  connect() {
    if (this.hasBarTarget) this.barTarget.hidden = false
    this.apply(this.storedRate())
  }

  select(event) {
    const rate = this.normalize(parseFloat(event.currentTarget.dataset.rate))
    this.apply(rate)
    this.memorize(rate)
  }

  apply(rate) {
    const valid = this.normalize(rate)
    if (this.hasMediaTarget) {
      this.mediaTarget.playbackRate = valid
      // `defaultPlaybackRate` tient le cap si le navigateur recharge la source
      // (changement de piste, reprise après une coupure réseau).
      this.mediaTarget.defaultPlaybackRate = valid
    }
    this.buttonTargets.forEach((button) => {
      const isActive = this.normalize(parseFloat(button.dataset.rate)) === valid
      button.setAttribute("aria-pressed", String(isActive))
    })
  }

  // Un taux inconnu (localStorage trafiqué, valeur d'une version future) ne
  // doit pas laisser la barre sans bouton actif : on retombe sur ×1.
  normalize(rate) {
    return RATES.includes(rate) ? rate : DEFAULT
  }

  storedRate() {
    try {
      return parseFloat(window.localStorage.getItem(KEY))
    } catch {
      return DEFAULT
    }
  }

  memorize(rate) {
    try {
      window.localStorage.setItem(KEY, String(rate))
    } catch {
      // Navigation privée : la vitesse vaut pour cette page, et c'est tout.
    }
  }
}
