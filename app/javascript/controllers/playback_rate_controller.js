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
const CLE = "terranova:playback-rate"
const TAUX = [ 1, 1.5, 2 ]
const DEFAUT = 1

export default class extends Controller {
  static targets = [ "media", "button", "bar" ]

  connect() {
    if (this.hasBarTarget) this.barTarget.hidden = false
    this.appliquer(this.tauxMemorise())
  }

  select(event) {
    const taux = this.normaliser(parseFloat(event.currentTarget.dataset.rate))
    this.appliquer(taux)
    this.memoriser(taux)
  }

  appliquer(taux) {
    const valide = this.normaliser(taux)
    if (this.hasMediaTarget) {
      this.mediaTarget.playbackRate = valide
      // `defaultPlaybackRate` tient le cap si le navigateur recharge la source
      // (changement de piste, reprise après une coupure réseau).
      this.mediaTarget.defaultPlaybackRate = valide
    }
    this.buttonTargets.forEach((bouton) => {
      const actif = this.normaliser(parseFloat(bouton.dataset.rate)) === valide
      bouton.setAttribute("aria-pressed", String(actif))
    })
  }

  // Un taux inconnu (localStorage trafiqué, valeur d'une version future) ne
  // doit pas laisser la barre sans bouton actif : on retombe sur ×1.
  normaliser(taux) {
    return TAUX.includes(taux) ? taux : DEFAUT
  }

  tauxMemorise() {
    try {
      return parseFloat(window.localStorage.getItem(CLE))
    } catch {
      return DEFAUT
    }
  }

  memoriser(taux) {
    try {
      window.localStorage.setItem(CLE, String(taux))
    } catch {
      // Navigation privée : la vitesse vaut pour cette page, et c'est tout.
    }
  }
}
