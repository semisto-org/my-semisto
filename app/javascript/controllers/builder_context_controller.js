import { Controller } from "@hotwired/stimulus"

// ISC-1141 (#1182) — LE CONTEXTE, CAPTÉ SANS RIEN DEMANDER.
//
// Quatre champs cachés du formulaire de dépôt, remplis par le navigateur parce
// que le serveur ne peut pas les connaître au rendu :
//
//   page_url  — `location.href`. Le serveur ne peut PAS le poser : le
//               formulaire arrive dans un Turbo Frame ouvert depuis n'importe
//               quelle page, et Turbo Drive a pu naviguer depuis le rendu du
//               shell. C'est exactement la raison pour laquelle l'ancien
//               `feedback_controller` réécrivait déjà `page` au clic.
//   route     — `controller#action`, déposé sur le <body> par le shell. La
//               route est la seule donnée stable : une URL change de forme, un
//               titre change de mot, la route ne bouge qu'avec le code.
//   interface — la lentille courante, déposée au même endroit.
//   viewport  — `innerWidth×innerHeight`. C'est la taille RÉELLE de la fenêtre,
//               celle où le défaut a été vu — pas la taille de l'écran, qui ne
//               dit rien d'une fenêtre à moitié large.
//
// `targetConnected` plutôt que `connect` : dans la modale, les champs arrivent
// APRÈS le contrôleur (le frame se charge derrière), et un `connect` unique
// aurait rempli des cibles qui n'existaient pas encore.
//
// Les deux autres champs du contexte — `user_agent` et `origin_hub` — ne sont
// PAS ici : le serveur les sait mieux que le client ne pourrait les déclarer, et
// une donnée qu'on peut poser côté serveur ne s'envoie pas depuis le formulaire.
export default class extends Controller {
  static targets = ["pageUrl", "route", "interface", "viewport"]

  pageUrlTargetConnected(field) {
    field.value = window.location.href
  }

  routeTargetConnected(field) {
    field.value = document.body?.dataset?.builderRoute || ""
  }

  interfaceTargetConnected(field) {
    field.value = document.body?.dataset?.builderInterface || ""
  }

  viewportTargetConnected(field) {
    field.value = `${window.innerWidth}×${window.innerHeight}`
  }
}
