import { Controller } from "@hotwired/stimulus"

// ISC-1140 (#1182) — LA MODALE DE CAPTURE, ET SON CHARGEMENT PARESSEUX.
//
// Successeur de `feedback_controller` : même place, même bouton, même geste —
// mais le formulaire est le NÔTRE (`/builder/requests/new?modal=1`, la lentille
// Builder habillée pour la modale) au lieu d'un formulaire Tally en iframe.
//
// Deux choses, et deux seulement :
//
//   1. LE CHARGEMENT PARESSEUX. Le Turbo Frame naît sans `src` : rien n'est
//      demandé au serveur tant qu'on n'a pas cliqué. C'est la propriété que
//      l'iframe Tally avait déjà, et elle compte davantage maintenant que la
//      réponse est une page de notre application — le lanceur est rendu sur
//      CHAQUE page connectée, et charger un formulaire partout coûterait une
//      requête par navigation, pour un geste qu'on fait une fois par semaine.
//
//   2. LE VIDAGE À LA FERMETURE. Sans lui, la fois suivante rouvrirait le
//      formulaire à moitié rempli de la fois d'avant, ou pire, le panneau de
//      confirmation d'une demande déjà envoyée — on croirait avoir déposé deux
//      fois. Retirer `src` décharge vraiment le document du frame.
//
// Ce qu'il ne fait PAS, volontairement : remplir les champs de contexte. C'est
// `builder_context_controller`, posé sur le FORMULAIRE, qui s'en charge — et
// c'est pour ça que la lentille (`/builder/requests/new`, sans modale) capte le
// même contexte sans une ligne de plus.
export default class extends Controller {
  static targets = ["frame"]
  static values = { src: String }

  // Le clic sur le lanceur. `modal#open` a déjà ouvert le <dialog> ; on pose le
  // `src` derrière, et Turbo va chercher le formulaire.
  //
  // #1253 — CE QUE DEVIENT LA VALEUR QU'ON POSE, et ça surprend une fois.
  // `<turbo-frame>` est un élément personnalisé : son `src` n'est pas réfléchi
  // en URL comme celui d'une `<iframe>`, c'est un `setAttribute` nu. L'attribut
  // vaut donc d'abord EXACTEMENT le chemin relatif qu'on lui donne
  // (`/builder/requests/new?modal=1`). Puis, quand la réponse arrive, Turbo le
  // RÉÉCRIT avec l'URL finale de cette réponse — absolue, redirections
  // comprises (`FrameController#loadResponse` : `this.sourceURL =
  // fetchResponse.response.url`). Deux valeurs successives, donc, pour une
  // seule demande : un test qui lit l'attribut sans attendre lit l'une ou
  // l'autre au hasard — c'était précisément le défaut de #1253.
  //
  // Conséquence utile ici : à la réouverture, reposer le chemin relatif diffère
  // toujours de l'absolue laissée par Turbo, si bien que le frame renavigue
  // même quand `reset` n'a pas encore joué — on ne rouvre jamais sur le
  // formulaire de la fois d'avant.
  load() {
    if (!this.hasFrameTarget) return
    this.frameTarget.src = this.srcValue
  }

  reset() {
    if (!this.hasFrameTarget) return
    this.frameTarget.removeAttribute("src")
    // Turbo garde le contenu rendu après avoir retiré `src` : on le vide aussi,
    // sans quoi la modale se rouvrirait sur l'ancien formulaire le temps que le
    // nouveau arrive — un clignotement qui donne à croire qu'on a cliqué deux
    // fois.
    this.frameTarget.replaceChildren()
    this.frameTarget.removeAttribute("complete")
  }
}
